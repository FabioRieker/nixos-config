//! Laberinto: a grid of walls appears and a maze is carved through it,
//! corridor by corridor. Then the maze is solved: a light floods from the
//! entrance along every corridor and, wherever it passes, the letters
//! light up. In the hold a spark runs the way out; at the end the walls
//! crumble.

use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const SX: i32 = 6;
const SY: i32 = 3;

struct Laberinto {
    tm: Tm,
    nw: i32,
    nh: i32,
    ox: i32,
    oy: i32,
    /// when each wall is knocked down (f32::MAX: never)
    h: Vec<f32>,
    v: Vec<f32>,
    /// flood distance of each room from the entrance, 0..1
    dist: Vec<f32>,
    /// the way out, room by room
    path: Vec<(i32, i32)>,
    carve_end: f32,
    head: Vec<(f32, i32, i32)>,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x6c616265);
    let nw = ((sc.cols - 1) / SX).max(2);
    let nh = ((sc.rows - 1) / SY).max(2);
    let ox = (sc.cols - nw * SX) / 2;
    let oy = (sc.rows - nh * SY) / 2;
    let idx = |i: i32, j: i32| (j * nw + i) as usize;
    // h: top wall of room (i, j), j in 0..=nh; v: left wall, i in 0..=nw
    let mut h = vec![f32::MAX; (nw * (nh + 1)) as usize];
    let mut v = vec![f32::MAX; ((nw + 1) * nh) as usize];
    let mut seen = vec![false; (nw * nh) as usize];
    let (c0, c1) = (0.6, tm.enter * 0.5);
    let total = (nw * nh - 1).max(1) as f32;
    let mut order = 0.0;
    let mut head = Vec::new();
    let start = (0, nh / 2);
    let mut stack = vec![start];
    seen[idx(start.0, start.1)] = true;
    while let Some(&(i, j)) = stack.last() {
        let mut nb = Vec::with_capacity(4);
        for (di, dj) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let (a, b) = (i + di, j + dj);
            if a >= 0 && b >= 0 && a < nw && b < nh && !seen[idx(a, b)] {
                nb.push((a, b, di, dj));
            }
        }
        if nb.is_empty() {
            stack.pop();
            continue;
        }
        let (a, b, di, dj) = nb[rng.below(nb.len())];
        let when = c0 + (c1 - c0) * order / total;
        order += 1.0;
        match (di, dj) {
            (1, 0) => v[(j * (nw + 1) + a) as usize] = when,
            (-1, 0) => v[(j * (nw + 1) + i) as usize] = when,
            (0, 1) => h[(b * nw + i) as usize] = when,
            _ => h[(j * nw + i) as usize] = when,
        }
        if (order as i32) % 3 == 0 {
            head.push((when, a, b));
        }
        seen[idx(a, b)] = true;
        stack.push((a, b));
    }
    // the doors: in on the left, out on the right
    let exit = (nw - 1, nh / 2 + rng.below(3) as i32 - 1);
    v[(start.1 * (nw + 1)) as usize] = c0;
    v[(exit.1 * (nw + 1) + nw) as usize] = c1;
    // solve: breadth-first through the open walls
    let open = |i: i32, j: i32, di: i32, dj: i32| -> bool {
        match (di, dj) {
            (1, 0) => v[(j * (nw + 1) + i + 1) as usize] < f32::MAX,
            (-1, 0) => v[(j * (nw + 1) + i) as usize] < f32::MAX,
            (0, 1) => h[((j + 1) * nw + i) as usize] < f32::MAX,
            _ => h[(j * nw + i) as usize] < f32::MAX,
        }
    };
    let mut d = vec![-1i32; (nw * nh) as usize];
    let mut prev = vec![usize::MAX; (nw * nh) as usize];
    let mut q = std::collections::VecDeque::new();
    d[idx(start.0, start.1)] = 0;
    q.push_back(start);
    let mut far = 1;
    while let Some((i, j)) = q.pop_front() {
        let dd = d[idx(i, j)];
        far = far.max(dd);
        for (di, dj) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let (a, b) = (i + di, j + dj);
            if a >= 0 && b >= 0 && a < nw && b < nh && d[idx(a, b)] < 0 && open(i, j, di, dj) {
                d[idx(a, b)] = dd + 1;
                prev[idx(a, b)] = idx(i, j);
                q.push_back((a, b));
            }
        }
    }
    let dist = d.iter().map(|&x| if x < 0 { 1.0 } else { x as f32 / far as f32 }).collect();
    let mut path = Vec::new();
    let mut cur = idx(exit.0, exit.1);
    while cur != usize::MAX {
        path.push(((cur as i32) % nw, (cur as i32) / nw));
        cur = prev[cur];
    }
    path.reverse();
    Box::new(Laberinto { tm, nw, nh, ox, oy, h, v, dist, path, carve_end: c1, head })
}

impl Laberinto {
    fn room_of(&self, x: i32, y: i32) -> Option<usize> {
        let (i, j) = ((x - self.ox) / SX, (y - self.oy) / SY);
        if x < self.ox || y < self.oy || i >= self.nw || j >= self.nh {
            return None;
        }
        Some((j * self.nw + i) as usize)
    }
    fn wall_up(&self, when: f32, t: f32, gone: f32, x: i32, y: i32) -> bool {
        // standing until carved; at the end they crumble in random order
        when > t && hf(x, y, 91) > gone
    }
}

impl Effect for Laberinto {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (fs, fe) = (self.carve_end, tm.enter * 0.95);
        let raw = (t - fs) / (fe - fs);
        let flood = raw.clamp(0.0, 1.0);
        let gone = smooth(0.0, 0.7, out);
        let wall_a = smooth(0.0, 0.8, t) * 0.55;
        let wall_c = sc.pal.dim.lerp(sc.pal.second, 0.25);
        let lit_c = sc.pal.main.lerp(Rgb(255, 255, 255), 0.15);
        let (nw, nh, ox, oy) = (self.nw, self.nh, self.ox, self.oy);

        // light in the corridors: the flood, and its bright front
        if flood > 0.0 {
            for j in 0..nh {
                for i in 0..nw {
                    let d = self.dist[(j * nw + i) as usize];
                    if d > flood {
                        continue;
                    }
                    let front = (1.0 - (raw - d) * 12.0).clamp(0.0, 1.0);
                    let k = (0.035 + front * 0.4) * (1.0 - smooth(0.0, 0.5, out));
                    for x in 0..SX + 1 {
                        for y in 0..SY + 1 {
                            cv.tint(ox + i * SX + x, oy + j * SY + y, lit_c, k * if x == 0 || y == 0 || x == SX || y == SY { 0.5 } else { 1.0 });
                        }
                    }
                    if front > 0.3 {
                        cv.puta(ox + i * SX + SX / 2, oy + j * SY + 1, '·', Rgb(255, 255, 255), front);
                    }
                }
            }
        }
        // the walls, joined at the corners with box-drawing characters
        let hu = |i: i32, j: i32| i >= 0 && i < nw && j >= 0 && j <= nh && self.wall_up(self.h[(j * nw + i) as usize], t, gone, i, j * 7);
        let vu = |i: i32, j: i32| i >= 0 && i <= nw && j >= 0 && j < nh && self.wall_up(self.v[(j * (nw + 1) + i) as usize], t, gone, i * 7, j);
        for j in 0..=nh {
            for i in 0..=nw {
                let (x, y) = (ox + i * SX, oy + j * SY);
                let (l, r, u, d) = (hu(i - 1, j), hu(i, j), vu(i, j - 1), vu(i, j));
                let ch = match (l, r, u, d) {
                    (true, true, true, true) => '┼',
                    (true, true, true, false) => '┴',
                    (true, true, false, true) => '┬',
                    (true, false, true, true) => '┤',
                    (false, true, true, true) => '├',
                    (true, true, false, false) => '─',
                    (false, false, true, true) => '│',
                    (false, true, false, true) => '┌',
                    (true, false, false, true) => '┐',
                    (false, true, true, false) => '└',
                    (true, false, true, false) => '┘',
                    (true, false, false, false) => '╴',
                    (false, true, false, false) => '╶',
                    (false, false, true, false) => '╵',
                    (false, false, false, true) => '╷',
                    _ => ' ',
                };
                if ch != ' ' {
                    cv.puta(x, y, ch, wall_c, wall_a);
                }
                if r {
                    for k in 1..SX {
                        cv.puta(x + k, y, '─', wall_c, wall_a);
                    }
                }
                if d {
                    for k in 1..SY {
                        cv.puta(x, y + k, '│', wall_c, wall_a);
                    }
                }
            }
        }
        // the digger, at work during the carving
        if t < self.carve_end {
            let k = self.head.partition_point(|h| h.0 < t);
            for back in 0..6 {
                if let Some(&(_, i, j)) = self.head.get(k.wrapping_sub(back)) {
                    cv.puta(ox + i * SX + SX / 2, oy + j * SY + 1, if back == 0 { '◆' } else { '·' }, sc.pal.second.lerp(Rgb(255, 255, 255), 0.5), 1.0 - back as f32 / 6.0);
                }
            }
        }
        // the way out, traced by a running spark in the hold
        if t > fe && !self.path.is_empty() {
            let pa = smooth(fe, fe + 1.0, t) * (1.0 - smooth(0.0, 0.4, out));
            let run = ((t - fe) * 14.0) as usize % (self.path.len() + 20);
            for (k, &(i, j)) in self.path.iter().enumerate() {
                let near = if run >= k { (1.0 - (run - k) as f32 / 14.0).max(0.0) } else { 0.0 };
                let (x, y) = (ox + i * SX + SX / 2, oy + j * SY + 1);
                if !sc.text.is_glyph(x, y) {
                    cv.puta(x, y, if near > 0.9 { '◆' } else { '·' }, sc.pal.second.lerp(Rgb(255, 255, 255), near), pa * (0.35 + 0.65 * near));
                }
            }
        }

        // the letters, lit by the flood as it reaches their rooms
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let d = self.room_of(g.x, g.y).map(|r| self.dist[r]).unwrap_or(1.0);
            let since = (flood - d) * (fe - fs);
            if since <= 0.0 && flood < 1.0 {
                continue;
            }
            let fade_out = smooth(0.3 + (1.0 - d) * 0.4, 0.5 + (1.0 - d) * 0.4, out);
            let flash = (-since.max(0.0) * 5.0).exp();
            let a = sc.a(i) * smooth(0.0, 0.25, since.max(0.0) + if flood >= 1.0 { 1.0 } else { 0.0 }) * (1.0 - fade_out);
            sc.put(cv, g, g.x, g.y, f.lerp(Rgb(255, 255, 255), flash * 0.35), b, a);
        }
    }
}
