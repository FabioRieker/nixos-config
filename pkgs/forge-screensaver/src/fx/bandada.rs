//! Bandada: a murmuration of birds wheels across the sky, then each bird
//! glides down to its place and the letters appear where they land; a few
//! keep flying. At the end they all take off and the flock leaves.

use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

#[derive(Clone, Copy)]
struct Bird {
    x: f32,
    y: f32,
    vx: f32,
    vy: f32,
    /// glyph it lands on (None: keeps flying)
    target: Option<usize>,
    land_at: f32,
    leave_at: f32,
    landed: bool,
    flap: f32,
}

struct Bandada {
    tm: Tm,
    birds: Vec<Bird>,
    /// glyph -> bird that carries it
    owner: Vec<usize>,
    rng: Rng,
    dim: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x6269726473);
    let ng = sc.text.glyphs.len();
    let n_land = ng.clamp(1, 520);
    let n_free = 40;
    let (cols, rows) = (sc.cols as f32, sc.rows as f32 * 2.0);
    let mut birds = Vec::new();
    // the flock starts off-screen on the left, in a loose cloud
    for k in 0..n_land + n_free {
        let target = if k < n_land && ng > 0 { Some(k * ng / n_land) } else { None };
        let (tx, _) = target.map(|g| (sc.text.glyphs[g].x as f32, 0.0)).unwrap_or((0.0, 0.0));
        birds.push(Bird {
            x: -rng.range(5.0, cols * 0.3),
            y: rows * 0.3 + rng.range(-rows * 0.15, rows * 0.15),
            vx: rng.range(18.0, 26.0),
            vy: rng.range(-3.0, 3.0),
            target,
            land_at: tm.enter * (0.42 + 0.3 * rng.f()) + (tx / cols) * 0.8,
            leave_at: tm.hold + (tm.len - tm.hold) * rng.range(0.0, 0.35),
            landed: false,
            flap: rng.range(0.0, 6.28),
        });
    }
    // each letter cell belongs to the bird that lands nearest to it
    let spots: Vec<(f32, f32)> = birds
        .iter()
        .filter_map(|b| b.target)
        .map(|g| (sc.text.glyphs[g].x as f32, sc.text.glyphs[g].y as f32 * 2.0))
        .collect();
    let owner = sc
        .text
        .glyphs
        .iter()
        .map(|g| {
            let (x, y) = (g.x as f32, g.y as f32 * 2.0);
            let mut best = (f32::MAX, 0);
            for (k, s) in spots.iter().enumerate() {
                let d = (s.0 - x).powi(2) + (s.1 - y).powi(2);
                if d < best.0 {
                    best = (d, k);
                }
            }
            best.1
        })
        .collect();
    let dim = sc.pal.text.lerp(sc.pal.blue, 0.2);
    Box::new(Bandada { tm, birds, owner, rng, dim })
}

impl Effect for Bandada {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let dt = dt.min(0.05);
        let (cols, rows) = (sc.cols as f32, sc.rows as f32 * 2.0);
        // the point the flock wheels around; it leaves the screen at the end
        let out = tm.p_out(t);
        let att = (
            cols * (0.5 + 0.32 * (t * 0.23).sin()) + out * out * cols * 1.6,
            rows * (0.38 + 0.18 * (t * 0.37).sin() * (t * 0.11).cos()) - out * rows * 0.5,
        );
        let n = self.birds.len();
        // flocking on a coarse grid of the flying birds
        let cell = 6.0;
        let gw = (cols / cell) as i32 + 3;
        let gh = (rows / cell) as i32 + 3;
        let mut grid: Vec<Vec<usize>> = vec![Vec::new(); (gw * gh) as usize];
        let key = |x: f32, y: f32| -> Option<usize> {
            let (i, j) = ((x / cell) as i32 + 1, (y / cell) as i32 + 1);
            (i >= 0 && j >= 0 && i < gw && j < gh).then(|| (j * gw + i) as usize)
        };
        for (i, b) in self.birds.iter().enumerate() {
            if !b.landed {
                if let Some(k) = key(b.x, b.y) {
                    grid[k].push(i);
                }
            }
        }
        let snapshot: Vec<Bird> = self.birds.clone();
        for i in 0..n {
            let b = snapshot[i];
            let mut nb = self.birds[i];
            nb.flap += dt * 9.0;
            if b.landed {
                if t >= tm.hold && t >= b.leave_at {
                    nb.landed = false;
                    nb.vx = self.rng.range(-8.0, 8.0);
                    nb.vy = -self.rng.range(14.0, 24.0);
                }
                self.birds[i] = nb;
                continue;
            }
            let (mut ax, mut ay) = (0.0, 0.0);
            let (mut cxs, mut cys, mut vxs, mut vys, mut cnt) = (0.0, 0.0, 0.0, 0.0, 0.0);
            let (gi, gj) = ((b.x / cell) as i32 + 1, (b.y / cell) as i32 + 1);
            for dj in -1..=1 {
                for di in -1..=1 {
                    let (i2, j2) = (gi + di, gj + dj);
                    if i2 < 0 || j2 < 0 || i2 >= gw || j2 >= gh {
                        continue;
                    }
                    for &o in &grid[(j2 * gw + i2) as usize] {
                        if o == i {
                            continue;
                        }
                        let ob = &snapshot[o];
                        let (dx, dy) = (ob.x - b.x, ob.y - b.y);
                        let d2 = dx * dx + dy * dy;
                        if d2 > 36.0 {
                            continue;
                        }
                        cxs += ob.x;
                        cys += ob.y;
                        vxs += ob.vx;
                        vys += ob.vy;
                        cnt += 1.0;
                        if d2 < 4.0 {
                            let k = 1.0 / d2.max(0.1);
                            ax -= dx * k * 6.0;
                            ay -= dy * k * 6.0;
                        }
                    }
                }
            }
            if cnt > 0.0 {
                ax += (cxs / cnt - b.x) * 0.8 + (vxs / cnt - b.vx) * 1.2;
                ay += (cys / cnt - b.y) * 0.8 + (vys / cnt - b.vy) * 1.2;
            }
            let seeking = b.target.is_some() && t >= b.land_at && t < tm.hold;
            if let (true, Some(g)) = (seeking, b.target) {
                let g = &sc.text.glyphs[g.min(sc.text.glyphs.len() - 1)];
                let (tx, ty) = (g.x as f32 + 0.5, g.y as f32 * 2.0 + 1.0);
                let (dx, dy) = (tx - b.x, ty - b.y);
                let d = (dx * dx + dy * dy).sqrt().max(0.01);
                // arrive: slow down near the spot
                let want = (d * 2.2).min(30.0);
                ax = (dx / d * want - b.vx) * 4.0;
                ay = (dy / d * want - b.vy) * 4.0;
                if d < 0.8 {
                    nb.landed = true;
                    nb.x = tx;
                    nb.y = ty;
                    nb.vx = 0.0;
                    nb.vy = 0.0;
                    self.birds[i] = nb;
                    continue;
                }
            } else {
                ax += (att.0 - b.x) * 0.25;
                ay += (att.1 - b.y) * 0.35;
                ay += (noise(b.x * 0.05, t * 0.5, 3) - 0.5) * 20.0;
            }
            nb.vx += ax * dt;
            nb.vy += ay * dt;
            let sp = (nb.vx * nb.vx + nb.vy * nb.vy).sqrt();
            let max = if seeking { 34.0 } else { 30.0 };
            let min = if seeking { 0.0 } else { 12.0 };
            if sp > max {
                nb.vx *= max / sp;
                nb.vy *= max / sp;
            } else if sp < min && sp > 0.0 {
                nb.vx *= min / sp;
                nb.vy *= min / sp;
            }
            nb.x += nb.vx * dt;
            nb.y += nb.vy * dt;
            self.birds[i] = nb;
        }

        // letters: shown where their bird sits
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let shown = match self.owner.get(i).and_then(|&o| self.birds.get(o)) {
                Some(bd) => bd.landed || t >= tm.hold && t < bd.leave_at,
                None => true,
            };
            if shown || (t >= tm.enter && t < tm.hold) {
                sc.put(cv, g, g.x, g.y, f, b, sc.a(i));
            }
        }
        // birds in flight
        let a = 1.0 - smooth(0.8, 1.0, out);
        for b in &self.birds {
            if b.landed {
                continue;
            }
            let up = (b.flap.sin() > 0.0) as usize;
            let ch = if b.vx.abs() > b.vy.abs() * 1.5 {
                ['ᵥ', 'v', '⌄', '˅'][up + if b.vx > 0.0 { 0 } else { 2 }]
            } else {
                ['v', '^'][up]
            };
            let ch = match ch {
                'ᵥ' | '⌄' | '˅' => if up == 1 { '^' } else { 'v' },
                c => c,
            };
            let col = self.dim.lerp(sc.pal.main, hf(b.x as i32 / 9, 0, 1) * 0.3);
            cv.puta(b.x as i32, (b.y / 2.0) as i32, ch, col, a * 0.95);
        }
    }
}
