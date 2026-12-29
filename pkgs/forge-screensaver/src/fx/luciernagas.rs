//! Luciérnagas: a summer night over tall grass. Fireflies rise out of it
//! and wander, blinking; wherever they drift over the letters they leave
//! them glowing, until the whole word is lit. In the hold they fall into
//! step and the letters pulse with their flashes. At the end they scatter
//! up into the dark and the light goes out of the letters bit by bit.

use super::kit::gh;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Fly {
    x: f32,
    y: f32,
    tx: f32,
    ty: f32,
    phase: f32,
    rate: f32,
}

struct Luciernagas {
    tm: Tm,
    flies: Vec<Fly>,
    /// when each cell was first lit (by cell index)
    lit: Vec<f32>,
    rng: Rng,
    glow: Rgb,
    grass: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x6c756369);
    let (cols, rows) = (sc.cols as f32, sc.rows as f32);
    let n = (sc.cols * sc.rows / 120).clamp(25, 220);
    let flies = (0..n)
        .map(|_| {
            let x = rng.range(0.0, cols);
            Fly { x, y: rows + rng.range(0.0, 6.0), tx: x, ty: rows * 0.7, phase: rng.range(0.0, 6.28), rate: rng.range(1.6, 2.6) }
        })
        .collect();
    let glow = Rgb(214, 255, 120).lerp(sc.pal.yellow, 0.25);
    let grass = Rgb(20, 46, 34).lerp(sc.pal.green, 0.15);
    Box::new(Luciernagas { tm, flies, lit: vec![f32::MAX; (sc.cols * sc.rows).max(0) as usize], rng, glow, grass })
}

impl Effect for Luciernagas {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let night = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));
        super::kit::sky(sc, cv, Rgb(5, 10, 22), Rgb(10, 24, 30).lerp(sc.pal.bg, 0.3), night);

        // far hills, then the grass swaying in front
        for x in 0..cols {
            let hill = rows as f32 * 0.78 - 4.0 * fbm(x as f32 * 0.02, 3.0, 441, 3);
            for y in hill as i32..rows {
                cv.tint(x, y, Rgb(8, 18, 20), night * 0.85);
            }
        }
        for x in 0..cols {
            let tall = 3.0 + 7.0 * fbm(x as f32 * 0.09, 0.0, 442, 2) + 2.0 * hf(x, 0, 443);
            let sway = (t * 0.9 + x as f32 * 0.07).sin() * 0.6 + (noise(x as f32 * 0.05, t * 0.3, 444) - 0.5) * 1.4;
            for k in 0..tall as i32 {
                let y = rows - 1 - k;
                let bend = sway * (k as f32 / tall).powi(2);
                let xx = x + bend.round() as i32;
                let ch = if k as f32 >= tall - 1.0 { if bend > 0.3 { '/' } else if bend < -0.3 { '\\' } else { '\'' } } else if bend > 0.5 { '/' } else if bend < -0.5 { '\\' } else { '|' };
                let col = self.grass.lerp(Rgb(60, 100, 60), k as f32 / tall * 0.35);
                cv.puta(xx, y, ch, col, night * 0.9);
            }
        }

        // the fireflies: wander, or home in on the letters while they light them
        let gather = t > tm.enter * 0.15 && out < 0.05;
        let glyphs = &sc.text.glyphs;
        let sync = smooth(tm.enter, tm.enter + 6.0, t);
        let beat = t * 2.1;
        for f in &mut self.flies {
            let dx = f.tx - f.x;
            let dy = f.ty - f.y;
            if dx * dx + dy * dy * 4.0 < 4.0 || self.rng.chance(dt * 0.4) {
                if gather && !glyphs.is_empty() && self.rng.chance(0.75) {
                    let g = glyphs[self.rng.below(glyphs.len())];
                    f.tx = g.x as f32 + self.rng.range(-3.0, 3.0);
                    f.ty = g.y as f32 + self.rng.range(-1.0, 1.0);
                } else {
                    f.tx = self.rng.range(0.0, cols as f32);
                    f.ty = self.rng.range(rows as f32 * 0.15, rows as f32 * 0.9);
                }
            }
            if out > 0.05 {
                f.ty = -10.0;
            }
            let wob = noise(f.x * 0.05, t * 0.4 + f.phase, 445) - 0.5;
            let sp = if out > 0.05 { 14.0 } else { 16.0 };
            let (dx, dy) = (f.tx - f.x, f.ty - f.y);
            let d = (dx * dx + dy * dy * 4.0).sqrt().max(0.1);
            f.x += (dx / d * sp + wob * 6.0) * dt;
            f.y += (dy / d * sp + (noise(f.y * 0.1, t * 0.5 + f.phase, 446) - 0.5) * 2.0) * dt;
            f.phase += dt * f.rate;
            // in the hold they fall into step with one another
            let target = beat;
            f.phase += ((target - f.phase + 3.14159).rem_euclid(6.28318) - 3.14159) * sync * dt * 0.8;
            // a firefly over the lettering lights the cells it passes
            if gather {
                let (fx, fy) = (f.x.round() as i32, f.y.round() as i32);
                for yy in fy - 1..=fy + 1 {
                    for xx in fx - 3..=fx + 3 {
                        if xx >= 0 && yy >= 0 && xx < cols && yy < rows && sc.text.is_glyph(xx, yy) {
                            let c = &mut self.lit[(yy * cols + xx) as usize];
                            if *c == f32::MAX {
                                *c = t;
                            }
                        }
                    }
                }
            }
        }
        for f in &self.flies {
            let blink = (f.phase.sin().max(0.0)).powi(3);
            let a = night * (0.15 + 0.85 * blink) * (1.0 - smooth(0.4, 0.9, out));
            let (x, y) = (f.x.round() as i32, f.y.round() as i32);
            for yy in y - 1..=y + 1 {
                for xx in x - 3..=x + 3 {
                    let dd = (((xx - x) as f32 / 3.5).powi(2) + ((yy - y) as f32 / 1.5).powi(2)).sqrt();
                    cv.tint(xx, yy, self.glow, (1.0 - dd).max(0.0) * a * 0.35);
                }
            }
            if !sc.text.is_glyph(x, y) || self.lit[((y.clamp(0, rows - 1)) * cols + x.clamp(0, cols - 1)) as usize] == f32::MAX {
                cv.puta(x, y, if blink > 0.5 { '•' } else { '·' }, self.glow.lerp(Rgb(255, 255, 230), blink * 0.5), a);
            }
        }

        // the letters: lit where the fireflies have been, all of them by
        // the end of the entrance; pulsing with the flashes in the hold
        let finish = smooth(tm.enter * 0.8, tm.enter, t);
        let pulse = (beat.sin().max(0.0)).powi(3) * sync;
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (fc, b) = sc.colors(g);
            let idx = (g.y.clamp(0, rows - 1) * cols + g.x.clamp(0, cols - 1)) as usize;
            let since = t - self.lit[idx];
            let k = if since >= 0.0 { smooth(0.0, 0.6, since) } else { 0.0 }.max(finish);
            if k <= 0.0 {
                continue;
            }
            let h = gh(g, 447);
            let gone = smooth(0.1 + h * 0.5, 0.3 + h * 0.5, out);
            let flash = (-since.max(0.0) * 2.0).exp() * (since >= 0.0) as i32 as f32;
            let col = fc.lerp(self.glow, flash * 0.6 + pulse * 0.25);
            cv.tint(g.x, g.y, self.glow, (pulse * 0.08 + flash * 0.15) * k);
            sc.put(cv, g, g.x, g.y, col, b, sc.a(i) * k * (1.0 - gone) * night);
        }
    }
}
