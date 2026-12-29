//! Escarcha: a cold night window. Frost creeps in from the edges in
//! branching crystals, feathers splitting off at sixty degrees, and the
//! letters freeze out of the cold as ice, glinting. In the hold the frost
//! sparkles and colour slowly seeps back into the letters. At the end it
//! thaws: the crystals melt back, drops run down and the letters drip away.

use super::kit::gh;
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Seg {
    a: (f32, f32),
    b: (f32, f32),
    t0: f32,
    t1: f32,
    depth: u8,
}

struct Escarcha {
    tm: Tm,
    segs: Vec<Seg>,
    drips: Vec<Part>,
    rng: Rng,
    ice: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x65736361);
    let (cols, rows) = (sc.cols as f32, sc.rows as f32);
    let mut segs = Vec::new();
    // seeds along the four edges, growing inwards
    let n = (sc.cols / 9).max(6);
    let speed = 9.0;
    for k in 0..n {
        let side = k % 4;
        let f = rng.f();
        let (x, y, ang) = match side {
            0 => (f * cols, 0.0, 1.5708),
            1 => (f * cols, rows - 1.0, -1.5708),
            2 => (0.0, f * rows, 0.0),
            _ => (cols - 1.0, f * rows, 3.14159),
        };
        let start = rng.range(0.2, tm.enter * 0.25);
        let mut stack = vec![(x, y, ang + rng.range(-0.5, 0.5), rng.range(14.0, 34.0), start, 0u8)];
        while let Some((x, y, ang, len, t0, depth)) = stack.pop() {
            let steps = (len / 3.0).ceil() as i32;
            let (mut px, mut py, mut pt) = (x, y, t0);
            for s in 0..steps {
                let jig = rng.range(-0.15, 0.15);
                let (nx, ny) = (px + (ang + jig).cos() * 3.0, py + (ang + jig).sin() * 1.5);
                let nt = pt + 3.0 / speed * (1.0 + depth as f32 * 0.5);
                segs.push(Seg { a: (px, py), b: (nx, ny), t0: pt, t1: nt, depth });
                // feathers at sixty degrees, shorter at each level
                if depth < 3 && s % 2 == 1 {
                    for side in [-1.0f32, 1.0] {
                        if rng.chance(0.75) {
                            stack.push((nx, ny, ang + side * 1.047, len * rng.range(0.25, 0.45), nt, depth + 1));
                        }
                    }
                }
                px = nx;
                py = ny;
                pt = nt;
            }
        }
    }
    let ice = Rgb(205, 232, 255).lerp(sc.pal.cyan, 0.15);
    Box::new(Escarcha { tm, segs, drips: Vec::new(), rng, ice })
}

impl Effect for Escarcha {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let night = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));
        let thaw = smooth(0.0, 0.7, out);
        super::kit::sky(sc, cv, Rgb(8, 14, 30), Rgb(14, 26, 46).lerp(sc.pal.bg, 0.3), night);
        // a mist of frost thickening towards the edges
        let cover = smooth(0.0, tm.enter, t) * (1.0 - thaw);
        for y in 0..rows {
            for x in 0..cols {
                let ex = (x.min(cols - 1 - x) as f32 / cols as f32 * 4.0).min(1.0);
                let ey = (y.min(rows - 1 - y) as f32 / rows as f32 * 3.0).min(1.0);
                let edge = 1.0 - ex.min(ey);
                let n = fbm(x as f32 * 0.08, y as f32 * 0.16, 491, 3);
                let k = (edge * 1.2 + n * 0.5 - 0.6).max(0.0) * cover;
                if k > 0.0 {
                    cv.tint(x, y, self.ice, k * 0.35);
                    if hf(x, y, 492) > 0.9 {
                        cv.puta(x, y, '·', self.ice, k * 0.8);
                    }
                }
            }
        }
        // the crystals, grown so far and melting back from the tips
        for s in &self.segs {
            if t < s.t0 {
                continue;
            }
            let grown = ((t - s.t0) / (s.t1 - s.t0)).clamp(0.0, 1.0);
            let melt = smooth(0.2, 0.8, thaw + s.depth as f32 * 0.1);
            if melt >= 1.0 {
                continue;
            }
            let a = (0.9 - s.depth as f32 * 0.15) * night * (1.0 - melt);
            let col = self.ice.lerp(Rgb(255, 255, 255), if s.depth == 0 { 0.4 } else { 0.0 });
            cv.line(s.a, s.b, grown, col, a, &|x, y| !sc.text.is_glyph(x, y));
            if grown >= 1.0 && s.depth >= 2 {
                cv.puta(s.b.0.round() as i32, s.b.1.round() as i32, '*', col, a * 0.7);
            }
        }

        // the letters: ice first, colour seeping back in the hold
        let freeze_at = tm.enter * 0.45;
        let colour = smooth(tm.enter + 1.0, tm.hold, t) * 0.65;
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let h = gh(g, 493);
            let at = freeze_at + h * tm.enter * 0.4 + g.gy * 0.6;
            let k = smooth(at, at + 0.8, t);
            if k <= 0.0 {
                continue;
            }
            // thawing runs from the top down, each cell dripping away
            let melt = smooth(0.15 + g.gy * 0.4 + h * 0.15, 0.35 + g.gy * 0.4 + h * 0.2, out);
            let glint = smooth(0.82, 0.95, noise(g.x as f32 * 0.4 - t * 0.7, g.y as f32 * 0.8, 494));
            let ice = self.ice.lerp(f, 0.25);
            let col = ice.lerp(f, colour + thaw * 0.3).lerp(Rgb(255, 255, 255), glint * 0.6);
            let bg = b.map(|b| self.ice.scale(0.45).lerp(b, colour + thaw * 0.3));
            let a = sc.a(i) * k * (1.0 - melt) * night;
            if k < 0.7 {
                super::kit::put_as(cv, g, g.x, g.y, if h > 0.5 { '░' } else { '▒' }, self.ice, bg, a);
            } else {
                sc.put(cv, g, g.x, g.y, col, bg, a);
            }
            if melt > 0.2 && melt < 0.9 && !sc.text.is_glyph(g.x, g.y + 1) && self.rng.chance(dt * 1.2) {
                self.drips.push(Part { x: g.x as f32, y: g.y as f32 + 1.0, vx: 0.0, vy: 2.0, life: self.rng.range(0.8, 1.8), age: 0.0, ch: '│', col: self.ice });
            }
        }
        for d in &mut self.drips {
            d.step(dt, 25.0, 0.0);
        }
        self.drips.retain(|d| d.alive() && d.y < rows as f32);
        for d in &self.drips {
            let k = d.fade();
            cv.puta(d.x as i32, d.y as i32, if d.vy > 8.0 { '│' } else { '╷' }, d.col, k * night);
        }
    }
}
