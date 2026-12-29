//! Cometa: a starry night; a comet arcs across the sky, its icy head
//! trailing a long tail of dust and a straight blue ion tail. Where the
//! dust drifts over the lettering it settles and glows into letters. In
//! the hold a few shooting stars fall. At the end the comet comes back the
//! other way and sweeps the letters into its tail.

use super::kit::gh;
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Cometa {
    tm: Tm,
    dust: Vec<Part>,
    lit: Vec<f32>,
    stars: Vec<(i32, i32, f32)>,
    meteors: Vec<Part>,
    rng: Rng,
    ice: Rgb,
    gold: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x636f6d65);
    let stars = (0..(sc.cols * sc.rows / 45).max(20)).map(|_| (rng.below(sc.cols.max(1) as usize) as i32, rng.below(sc.rows.max(1) as usize) as i32, rng.f())).collect();
    let ice = Rgb(200, 235, 255).lerp(sc.pal.cyan, 0.2);
    let gold = Rgb(255, 214, 150).lerp(sc.pal.main, 0.3);
    Box::new(Cometa { tm, dust: Vec::new(), lit: vec![f32::MAX; (sc.cols * sc.rows).max(0) as usize], stars, meteors: Vec::new(), rng, ice, gold })
}

impl Cometa {
    /// Where the comet's head is on its pass, s in 0..1, and which way it goes.
    fn head(&self, sc: &Scene, s: f32, back: bool) -> (f32, f32) {
        let (cols, rows) = (sc.cols as f32, sc.rows as f32);
        let s = if back { 1.0 - s } else { s };
        let (x0, y0) = (-cols * 0.15, rows * 0.1);
        let (x2, y2) = (cols * 1.15, rows * 0.35);
        let (x1, y1) = (cols * 0.5, 2.0 * sc.text.cy() - 0.5 * (y0 + y2));
        let u = 1.0 - s;
        (u * u * x0 + 2.0 * u * s * x1 + s * s * x2, u * u * y0 + 2.0 * u * s * y1 + s * s * y2)
    }
}

impl Effect for Cometa {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let night = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));
        super::kit::sky(sc, cv, Rgb(4, 6, 18), Rgb(16, 18, 38).lerp(sc.pal.bg, 0.3), night);
        for &(x, y, k) in &self.stars {
            let tw = 0.6 + 0.4 * (t * (0.7 + k * 2.0) + k * 30.0).sin();
            cv.puta(x, y, if k > 0.92 { '•' } else if k > 0.6 { '∙' } else { '·' }, Rgb(215, 220, 255), night * (0.2 + 0.5 * k) * tw);
        }

        // the passes: in during the entrance, back during the exit
        let pass_in = ((t - tm.enter * 0.08) / (tm.enter * 0.7)).clamp(0.0, 1.0);
        let pass_out = ((t - tm.hold) / ((tm.len - tm.hold) * 0.6)).clamp(0.0, 1.0);
        let active = if t < tm.hold { (pass_in > 0.0 && pass_in < 1.0).then_some((pass_in, false)) } else { (pass_out > 0.0 && pass_out < 1.0).then_some((pass_out, true)) };
        if let Some((s, back)) = active {
            let (hx, hy) = self.head(sc, s, back);
            let (px, py) = self.head(sc, (s - 0.01).max(0.0), back);
            let (vx, vy) = (hx - px, hy - py);
            let vl = (vx * vx + vy * vy).sqrt().max(1e-3);
            let (dx, dy) = (vx / vl, vy / vl);
            // shed dust behind, fanning out
            for _ in 0..(dt * 900.0) as usize {
                let spread = self.rng.range(-1.0, 1.0);
                let sp = self.rng.range(4.0, 18.0);
                self.dust.push(Part {
                    x: hx + self.rng.range(-1.0, 1.0),
                    y: hy + self.rng.range(-0.5, 0.5),
                    vx: -dx * sp - dy * spread * 10.0,
                    vy: (-dy * sp + dx * spread * 10.0) * 0.5,
                    life: self.rng.range(1.0, 3.2),
                    age: 0.0,
                    ch: if self.rng.chance(0.3) { '∙' } else { '·' },
                    col: self.gold.lerp(Rgb(255, 255, 255), self.rng.f() * 0.5),
                });
            }
            // the ion tail: a straight, fading blue line
            for k in 0..60 {
                let f = k as f32;
                let (x, y) = (hx - dx * f * 1.5, hy - dy * f * 1.5 - f * 0.05);
                cv.tint(x.round() as i32, y.round() as i32, self.ice, (1.0 - f / 60.0).powi(2) * 0.45 * night);
                if k % 2 == 0 {
                    cv.puta(x.round() as i32, y.round() as i32, slope_char(dx, dy * 2.0), self.ice, (1.0 - f / 60.0) * 0.6 * night);
                }
            }
            // the head: a bright core in a soft coma
            for y in (hy - 3.0) as i32..=(hy + 3.0) as i32 {
                for x in (hx - 6.0) as i32..=(hx + 6.0) as i32 {
                    let d = (((x as f32 - hx) / 6.0).powi(2) + ((y as f32 - hy) / 3.0).powi(2)).sqrt();
                    cv.tint(x, y, self.ice.lerp(Rgb(255, 255, 255), 0.5), (1.0 - d).max(0.0).powi(2) * night * 0.9);
                }
            }
            cv.puta(hx.round() as i32, hy.round() as i32, '●', Rgb(255, 255, 255), night);
        }
        // the dust drifts and fades; over the letters it lights them
        for p in &mut self.dust {
            p.step(dt, 0.0, 0.8);
        }
        self.dust.retain(|p| p.alive());
        for p in &self.dust {
            let (x, y) = (p.x.round() as i32, p.y.round() as i32);
            let k = p.fade();
            if out <= 0.0 && x >= 0 && y >= 0 && x < cols && y < rows && sc.text.is_glyph(x, y) {
                let c = &mut self.lit[(y * cols + x) as usize];
                if *c == f32::MAX {
                    *c = t;
                }
            }
            cv.tint(x, y, p.col, k * 0.12 * night);
            cv.puta(x, y, p.ch, p.col, k * night * 0.8);
        }

        // shooting stars in the hold
        if t > tm.enter && out <= 0.0 && self.rng.chance(dt * 0.35) {
            let x = self.rng.range(0.0, cols as f32);
            self.meteors.push(Part { x, y: self.rng.range(0.0, rows as f32 * 0.4), vx: self.rng.range(30.0, 50.0) * if self.rng.chance(0.5) { 1.0 } else { -1.0 }, vy: self.rng.range(8.0, 14.0), life: 0.6, age: 0.0, ch: '•', col: Rgb(255, 255, 255) });
        }
        for m in &mut self.meteors {
            m.step(dt, 0.0, 0.0);
        }
        self.meteors.retain(|m| m.alive());
        for m in &self.meteors {
            let (dx, dy) = (m.vx * 0.12, m.vy * 0.12);
            cv.line((m.x - dx, m.y - dy), (m.x, m.y), 1.0, Rgb(230, 235, 255), m.fade() * 0.7 * night, &|_, _| true);
        }

        // the letters
        let finish = smooth(tm.enter * 0.85, tm.enter, t);
        let sweep_s = pass_out;
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let idx = (g.y.clamp(0, rows - 1) * cols + g.x.clamp(0, cols - 1)) as usize;
            let since = t - self.lit[idx];
            let k = if since >= 0.0 { smooth(0.0, 0.7, since) } else { 0.0 }.max(finish);
            if k <= 0.0 {
                continue;
            }
            let h = gh(g, 471);
            // swept away when the returning comet passes over its column
            let passed = 1.0 - (g.x as f32 / cols as f32);
            let gone = smooth(passed - 0.05, passed + 0.15 + h * 0.1, sweep_s);
            let glow = (-since.max(0.0) * 1.5).exp() * (since >= 0.0) as i32 as f32;
            let col = f.lerp(self.gold.lerp(Rgb(255, 255, 255), 0.4), glow * 0.6);
            if gone > 0.02 {
                let x = g.x as f32 - gone * gone * (30.0 + h * 40.0);
                let y = g.y as f32 - gone * (2.0 + h * 6.0);
                cv.puta(x.round() as i32, y.round() as i32, if gone < 0.3 { '•' } else { '·' }, col, sc.a(i) * (1.0 - gone) * night);
            } else {
                sc.put(cv, g, g.x, g.y, col, b, sc.a(i) * k * night);
            }
        }
    }
}
