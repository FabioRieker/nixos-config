//! Pergamino: a scroll of parchment unrolls; a pen writes the letters in
//! ink that goes on wet and dries dark, and a wax seal is pressed below.
//! At the end the edges catch fire: a glowing line eats inward, the paper
//! chars and curls away in smoke.

use super::kit::{gh, pen_at, pen_path};
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Pergamino {
    tm: Tm,
    box_: (i32, i32, i32, i32),
    path: Vec<(f32, f32, f32)>,
    reveal: Vec<f32>,
    smoke: Vec<Part>,
    version: u32,
    rng: Rng,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mx = (sc.text.width() / 9).clamp(4, 18);
    let my = (sc.text.height() / 3).clamp(2, 6);
    let b = ((sc.text.x0 - mx).max(2), (sc.text.y0 - my).max(1), (sc.text.x1 + mx).min(sc.cols - 3), (sc.text.y1 + my).min(sc.rows - 2));
    let (path, reveal) = pen_path(&sc.text, tm.enter * 0.3, tm.enter * 0.6, 5.0);
    Box::new(Pergamino { tm, box_: b, path, reveal, smoke: Vec::new(), version: sc.version, rng: Rng::new(sc.seed ^ 0x70657267) })
}

impl Effect for Pergamino {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        if sc.version != self.version {
            // a new time on the clock: write the changed digits again quickly
            let (_, r) = pen_path(&sc.text, t - 0.5, 0.01, 0.0);
            self.reveal = r;
            self.version = sc.version;
        }
        let (x0, y0, x1, y1) = self.box_;
        let cx = (x0 + x1) as f32 / 2.0;
        let hw = (x1 - x0) as f32 / 2.0;
        // unrolling sideways from the middle
        let unroll = ease_io(smooth(0.2, tm.enter * 0.28, t));
        let (ux0, ux1) = ((cx - hw * unroll).round() as i32, (cx + hw * unroll).round() as i32);
        let paper = Rgb(222, 203, 160).lerp(sc.pal.text, 0.12);
        let edge = Rgb(176, 146, 98);
        let ink_wet = Rgb(40, 34, 70).lerp(sc.pal.blue, 0.3);
        let ink = Rgb(42, 26, 18).lerp(sc.pal.main.scale(0.3), 0.25);
        // the burn: distance inward from the edge, wavy, growing
        let burn = smooth(0.0, 0.9, out) * 1.15;
        let pw = (x1 - x0).max(1) as f32;
        let ph = (y1 - y0).max(1) as f32;
        let burn_at = |x: i32, y: i32| -> f32 {
            let ex = ((x - x0).min(x1 - x) as f32 / (pw * 0.5)).clamp(0.0, 1.0);
            let ey = ((y - y0).min(y1 - y) as f32 / (ph * 0.5)).clamp(0.0, 1.0);
            ex.min(ey) + (noise(x as f32 * 0.12, y as f32 * 0.3, 141) - 0.5) * 0.35
        };
        let paper_a = smooth(0.0, 0.6, t);
        for y in y0..=y1 {
            for x in ux0.max(x0)..=ux1.min(x1) {
                let b = burn_at(x, y);
                if burn > 0.0 && b < burn - 0.04 {
                    continue;
                }
                let n = fbm(x as f32 * 0.08, y as f32 * 0.25, 142, 3);
                let border = ((x - x0).min(x1 - x).min((y - y0) * 2).min((y1 - y) * 2) as f32 / 6.0).min(1.0);
                let mut c = edge.lerp(paper, border).lerp(edge, (n - 0.5).max(0.0) * 0.7);
                // charring just inside the burning line
                if burn > 0.0 {
                    let d = b - burn;
                    if d < 0.06 {
                        c = c.lerp(Rgb(60, 32, 14), smooth(0.06, 0.0, d));
                    }
                    if d < 0.0 {
                        let ember = heat(0.6 + 0.3 * noise(x as f32 * 0.5, t * 4.0, 143));
                        cv.tint(x, y, ember, 0.9);
                        cv.puta(x, y, if hf(x, y, (t * 10.0) as u32) > 0.5 { '▒' } else { '░' }, heat(0.8), 0.8);
                        if self.rng.chance(dt * 0.3) {
                            self.smoke.push(Part { x: x as f32, y: y as f32, vx: self.rng.range(-1.0, 1.0), vy: self.rng.range(-4.0, -2.0), life: self.rng.range(1.0, 2.5), age: 0.0, ch: '~', col: Rgb(120, 110, 100) });
                        }
                        continue;
                    }
                }
                cv.tint(x, y, c, paper_a);
                if hf(x, y, 144) > 0.94 {
                    cv.puta(x, y, if hf(x, y, 145) > 0.5 { '·' } else { '\'' }, c.scale(0.8), 0.5 * paper_a);
                }
            }
        }
        // the rolls at both ends while it opens (and after, as wooden rods)
        if unroll > 0.0 && burn < 0.3 {
            let rod = Rgb(110, 70, 40).lerp(sc.pal.bg, 0.2);
            for &x in &[ux0 - 1, ux1 + 1] {
                for y in y0 - 1..=y1 + 1 {
                    cv.tint(x, y, rod, 0.9 * (1.0 - burn / 0.3));
                    cv.puta(x, y, if y == y0 - 1 || y == y1 + 1 { '▪' } else { '║' }, rod.lerp(Rgb(220, 180, 120), 0.4), 0.9 * (1.0 - burn / 0.3));
                }
            }
        }

        // the ink
        let pen = pen_at(&self.path, t);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            if g.x < ux0 || g.x > ux1 {
                continue;
            }
            let rt = *self.reveal.get(i).unwrap_or(&tm.enter);
            let since = t - rt;
            if since <= 0.0 {
                continue;
            }
            let b = burn_at(g.x, g.y);
            if burn > 0.0 && b < burn - 0.04 {
                continue;
            }
            let dry = smooth(0.0, 2.5, since);
            let col = ink_wet.lerp(ink, dry);
            let a = sc.a(i) * smooth(0.0, 0.15, since);
            cv.puta(g.x, g.y, g.ch, col, a);
            if since < 0.6 {
                // the wet ink bleeding into the paper
                cv.tint(g.x + 1, g.y, ink_wet, 0.15 * (1.0 - since / 0.6));
            }
            if gh(g, 146) > 0.97 && dry > 0.5 {
                cv.tint(g.x, g.y, ink, 0.25);
            }
        }
        if let Some((px, py)) = pen {
            // the nib and its shadow
            cv.puta(px.round() as i32 + 1, py.round() as i32 - 1, '╱', Rgb(30, 20, 14), 0.9);
            cv.puta(px.round() as i32 + 2, py.round() as i32 - 2, '╱', Rgb(140, 100, 60), 0.9);
            cv.puta(px.round() as i32 + 3, py.round() as i32 - 3, '╱', Rgb(200, 180, 150), 0.7);
        }
        // the wax seal, pressed when the writing is done
        let seal_t = tm.enter * 0.93;
        if t > seal_t && burn < 0.5 && y1 - 1 > sc.text.y1 {
            let k = smooth(seal_t, seal_t + 0.35, t);
            let wax = sc.pal.red.saturate(1.2).lerp(Rgb(150, 20, 30), 0.5);
            let (sx, sy) = (x1 - 6, y1 - 2);
            let drop = ((1.0 - k) * 3.0) as i32;
            for (dx, dy, ch) in [(-1, 0, '▐'), (0, 0, '█'), (1, 0, '▌'), (0, -1, '▄'), (0, 1, '▀')] {
                cv.puta(sx + dx, sy + dy - drop, ch, wax, k);
            }
            cv.puta(sx, sy - drop, '◈', wax.lerp(Rgb(255, 210, 160), 0.4), k * 0.9);
        }
        for p in &mut self.smoke {
            p.step(dt, -1.5, 0.4);
        }
        self.smoke.retain(|p| p.alive());
        for p in &self.smoke {
            let k = p.fade();
            let ch = ['~', '≈', '°', '·'][((1.0 - k) * 3.99) as usize];
            cv.puta((p.x + (p.age * 2.5).sin() * 1.5) as i32, p.y as i32, ch, p.col, k * 0.6);
        }
    }
}
