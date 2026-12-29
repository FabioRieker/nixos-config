//! Incienso: three sticks of incense burn in the dark, their tips glowing.
//! Ribbons of smoke curl up from them, drift across and gather into the
//! letters, which hang in the air as soft, slowly stirring smoke. At the
//! end a draught breaks them into wisps that curl away.

use super::kit::gh;
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Incienso {
    tm: Tm,
    smoke: Vec<Part>,
    lit: Vec<f32>,
    sticks: Vec<(f32, f32)>,
    rng: Rng,
    ember: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let (cols, rows) = (sc.cols as f32, sc.rows as f32);
    let base = rows - 1.0;
    let cx = sc.text.cx();
    let gap = (cols * 0.06).max(6.0);
    let sticks = vec![(cx - gap, base), (cx, base), (cx + gap, base)];
    let ember = Rgb(255, 120, 50).lerp(sc.pal.red, 0.2);
    Box::new(Incienso { tm, smoke: Vec::new(), lit: vec![f32::MAX; (sc.cols * sc.rows).max(0) as usize], sticks, rng: Rng::new(sc.seed ^ 0x696e6365), ember })
}

/// A swirling flow for the smoke to ride on.
fn curl(x: f32, y: f32, t: f32) -> (f32, f32) {
    let e = 0.5;
    let n = |x: f32, y: f32| noise(x * 0.05, y * 0.1 - t * 0.2, 511);
    let dx = (n(x, y + e) - n(x, y - e)) / (2.0 * e);
    let dy = (n(x + e, y) - n(x - e, y)) / (2.0 * e);
    (dx * 60.0, -dy * 30.0)
}

impl Effect for Incienso {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let dark = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));
        super::kit::sky(sc, cv, Rgb(10, 8, 12), Rgb(22, 16, 20).lerp(sc.pal.bg, 0.3), dark);
        let grey = Rgb(190, 186, 200).lerp(sc.pal.text, 0.2);
        let stick_h = (rows as f32 * 0.22).max(4.0);
        let gather = t > tm.enter * 0.1 && out <= 0.0;
        let glyphs = &sc.text.glyphs;
        // the sticks and their burning tips
        for (k, &(x, y)) in self.sticks.iter().enumerate() {
            let lean = (k as f32 - 1.0) * 0.12;
            for s in 0..stick_h as i32 {
                let xx = x + lean * s as f32 * 2.0;
                cv.puta(xx.round() as i32, (y - s as f32) as i32, '│', Rgb(90, 50, 40), dark);
            }
            let (tx, ty) = (x + lean * stick_h * 2.0, y - stick_h);
            let pulse = 0.7 + 0.3 * (t * 2.0 + k as f32).sin();
            cv.tint(tx.round() as i32, ty as i32, self.ember, dark * pulse * 0.6);
            cv.puta(tx.round() as i32, ty as i32, '•', self.ember.lerp(Rgb(255, 220, 150), pulse * 0.4), dark);
            // a ribbon of smoke from each tip
            if out < 0.6 {
                for _ in 0..(dt * 140.0) as usize {
                    let to = if gather && !glyphs.is_empty() && self.rng.chance(0.7) {
                        let g = glyphs[self.rng.below(glyphs.len())];
                        Some((g.x as f32, g.y as f32))
                    } else {
                        None
                    };
                    let (vx, vy) = match to {
                        Some((gx, gy)) => ((gx - tx) * 0.12, (gy - ty) * 0.25 - 1.0),
                        None => (self.rng.range(-1.0, 1.0), -self.rng.range(4.0, 7.0)),
                    };
                    self.smoke.push(Part { x: tx, y: ty - 1.0, vx, vy, life: self.rng.range(2.5, 5.0), age: 0.0, ch: '~', col: grey });
                }
            }
        }
        for p in &mut self.smoke {
            let (cx, cy) = curl(p.x, p.y, t);
            let k = (p.age / 1.0).min(1.0);
            p.x += (p.vx + cx * k * 0.35) * dt;
            p.y += (p.vy + cy * k * 0.35) * dt;
            p.vy *= 1.0 - dt * 0.15;
            p.age += dt;
            let (x, y) = (p.x.round() as i32, p.y.round() as i32);
            if gather && x >= 0 && y >= 0 && x < cols && y < rows && sc.text.is_glyph(x, y) {
                let c = &mut self.lit[(y * cols + x) as usize];
                if *c == f32::MAX {
                    *c = t;
                }
            }
        }
        self.smoke.retain(|p| p.alive() && p.y > -2.0);
        for p in &self.smoke {
            let k = p.fade() * (p.age * 2.0).min(1.0);
            let (x, y) = (p.x.round() as i32, p.y.round() as i32);
            let ch = if p.vx.abs() > p.vy.abs() * 1.5 { '~' } else if p.vx * p.vy > 0.0 { ')' } else { '(' };
            cv.tint(x, y, grey, k * 0.05 * dark);
            if !sc.text.is_glyph(x, y) {
                cv.puta(x, y, ch, grey, k * 0.35 * dark);
            }
        }

        // the letters, made of smoke: soft, stirring, and blown away at the end
        let finish = smooth(tm.enter * 0.8, tm.enter, t);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let idx = (g.y.clamp(0, rows - 1) * cols + g.x.clamp(0, cols - 1)) as usize;
            let since = t - self.lit[idx];
            let k = if since >= 0.0 { smooth(0.0, 1.2, since) } else { 0.0 }.max(finish);
            if k <= 0.0 {
                continue;
            }
            let h = gh(g, 512);
            let stir = noise(g.x as f32 * 0.12 + t * 0.3, g.y as f32 * 0.25 - t * 0.5, 513);
            let col = grey.lerp(f, 0.35 + 0.5 * smooth(tm.enter * 0.6, tm.enter + 2.0, t)).lerp(Rgb(240, 236, 245), (stir - 0.6).max(0.0));
            let a = sc.a(i) * k * (0.65 + 0.35 * stir) * dark;
            let leave = smooth(0.05 + g.gx * 0.4 + h * 0.15, 0.35 + g.gx * 0.4 + h * 0.2, out);
            if leave > 0.02 {
                let (cx, cy) = curl(g.x as f32, g.y as f32, t);
                let x = g.x as f32 + leave * leave * (25.0 + cx * 0.4);
                let y = g.y as f32 + leave * (cy * 0.3 - 6.0 * h);
                cv.puta(x.round() as i32, y.round() as i32, if h > 0.5 { '~' } else { '(' }, col, a * (1.0 - leave));
            } else {
                sc.put(cv, g, g.x, g.y, col, b.map(|b| b.lerp(grey.scale(0.3), 0.4)), a);
            }
        }
    }
}
