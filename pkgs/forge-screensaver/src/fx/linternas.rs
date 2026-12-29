//! Linternas: a night river; paper lanterns are let go from the water and
//! rise, swaying, their light doubled in the ripples below. As they drift
//! up through the lettering they kindle it with a warm glow. At the end
//! the letters themselves come loose as tiny lanterns and float away.

use super::kit::gh;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Lantern {
    x: f32,
    y: f32,
    vy: f32,
    big: bool,
    phase: f32,
    born: f32,
}

struct Linternas {
    tm: Tm,
    lanterns: Vec<Lantern>,
    lit: Vec<f32>,
    rng: Rng,
    warm: Rgb,
    stars: Vec<(i32, i32, f32)>,
    next: f32,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x6c696e74);
    let warm = Rgb(255, 170, 80).lerp(sc.pal.yellow, 0.2);
    let stars = (0..(sc.cols * sc.rows / 90).max(10)).map(|_| (rng.below(sc.cols.max(1) as usize) as i32, rng.below((sc.rows as usize * 2 / 3).max(1)) as i32, rng.f())).collect();
    Box::new(Linternas { tm, lanterns: Vec::new(), lit: vec![f32::MAX; (sc.cols * sc.rows).max(0) as usize], rng, warm, stars, next: 0.3 })
}

impl Effect for Linternas {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let water = rows - (rows / 6).max(3);
        let night = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));
        super::kit::sky(sc, cv, Rgb(6, 8, 22), Rgb(26, 20, 40).lerp(sc.pal.bg, 0.3), night);
        for &(x, y, k) in &self.stars {
            let tw = 0.5 + 0.5 * (t * (1.0 + k * 2.0) + k * 20.0).sin();
            cv.puta(x, y, if k > 0.9 { '•' } else { '·' }, Rgb(210, 210, 235), night * (0.15 + 0.35 * k) * (0.6 + 0.4 * tw));
        }

        // new lanterns from the water, more of them under the lettering
        let rate = if t < tm.enter { 9.0 } else if out <= 0.0 { 2.5 } else { 1.0 };
        while self.next < t {
            self.next += 1.0 / rate * self.rng.range(0.5, 1.5);
            let x = if self.rng.chance(0.7) { self.rng.range(sc.text.x0 as f32 - 4.0, sc.text.x1 as f32 + 4.0) } else { self.rng.range(0.0, cols as f32) };
            let big = self.rng.chance(0.25);
            self.lanterns.push(Lantern { x, y: water as f32 + 1.0, vy: self.rng.range(2.5, 5.0) * if big { 1.3 } else { 1.0 }, big, phase: self.rng.range(0.0, 6.28), born: t });
        }
        for l in &mut self.lanterns {
            l.y -= l.vy * dt;
            l.x += (t * 0.7 + l.phase).sin() * 0.6 * dt;
        }
        self.lanterns.retain(|l| l.y > -4.0);

        // their light: halos in the sky and kindling the letters
        for l in &self.lanterns {
            let flick = 0.85 + 0.15 * noise(t * 4.0, l.phase * 10.0, 451);
            let rise = smooth(0.0, 0.8, t - l.born);
            let (rx, ry) = if l.big { (7.0, 3.0) } else { (4.5, 2.0) };
            let a = night * flick * rise * (1.0 - smooth(0.0, 6.0, (water as f32 - l.y) - rows as f32 * 0.75));
            for y in (l.y - ry) as i32..=(l.y + ry) as i32 {
                for x in (l.x - rx) as i32..=(l.x + rx) as i32 {
                    let d = (((x as f32 - l.x) / rx).powi(2) + ((y as f32 - l.y) / ry).powi(2)).sqrt();
                    if d < 1.0 {
                        cv.tint(x, y, self.warm, (1.0 - d).powi(2) * a * 0.35);
                        if d < 0.75 && x >= 0 && y >= 0 && x < cols && y < rows && sc.text.is_glyph(x, y) && out <= 0.0 {
                            let c = &mut self.lit[(y * cols + x) as usize];
                            if *c == f32::MAX {
                                *c = t;
                            }
                        }
                    }
                }
            }
            let (x, y) = (l.x.round() as i32, l.y.round() as i32);
            let body = self.warm.lerp(Rgb(255, 235, 190), 0.3 * flick);
            if l.big {
                for dx in 0..2 {
                    cv.puta(x + dx, y - 1, '▄', Rgb(120, 50, 30), a);
                    cv.tint(x + dx, y, body, a);
                    cv.puta(x + dx, y, '█', body, a);
                    cv.puta(x + dx, y + 1, '▀', self.warm.scale(0.7), a);
                }
            } else {
                cv.tint(x, y, body.scale(0.6), a);
                cv.puta(x, y, '▮', body, a);
            }
        }

        // the river: ripples, and the lanterns' light broken up in them
        let mut colglow = vec![0f32; cols.max(0) as usize];
        for l in &self.lanterns {
            let height = (water as f32 - l.y).max(0.0);
            let fall = (1.0 - height / (rows as f32 * 0.35)).max(0.0);
            for x in (l.x - 1.5).floor() as i32..=(l.x + 1.5).ceil() as i32 {
                if x >= 0 && x < cols {
                    let dx = (x as f32 - l.x).abs();
                    let v = (1.0 - dx / 2.0).max(0.0) * fall;
                    let c = &mut colglow[x as usize];
                    *c = c.max(v);
                }
            }
        }
        for y in water..rows {
            let k = (y - water) as f32 / (rows - water).max(1) as f32;
            for x in 0..cols {
                let w = noise(x as f32 * 0.12 + t * 0.4, y as f32 * 0.9, 452);
                cv.tint(x, y, Rgb(8, 14, 30).lerp(sc.pal.blue.scale(0.3), 0.3), night);
                let glow = colglow[x as usize];
                let shimmer = smooth(0.4, 0.7, noise(x as f32 * 0.6, y as f32 * 1.3 - t * 1.5, 453));
                if glow > 0.05 {
                    cv.tint(x, y, self.warm, glow * 0.35 * night * (0.5 + 0.5 * shimmer));
                    if shimmer > 0.5 && glow > 0.4 {
                        cv.puta(x, y, '─', self.warm.lerp(Rgb(255, 230, 190), 0.3), glow * night * (1.0 - k * 0.5));
                    }
                } else if w > 0.62 {
                    cv.puta(x, y, '~', Rgb(60, 80, 120), night * 0.35 * (1.0 - k * 0.4));
                }
            }
        }

        // the letters: warm where a lantern passed, all lit by the end of
        // the entrance; at the end they float off as lanterns themselves
        let finish = smooth(tm.enter * 0.85, tm.enter, t);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let idx = (g.y.clamp(0, rows - 1) * cols + g.x.clamp(0, cols - 1)) as usize;
            let since = t - self.lit[idx];
            let k = if since >= 0.0 { smooth(0.0, 0.8, since) } else { 0.0 }.max(finish);
            if k <= 0.0 {
                continue;
            }
            let h = gh(g, 454);
            let leave = smooth(0.05 + h * 0.55, 0.35 + h * 0.55, out);
            let flick = 0.9 + 0.1 * noise(g.x as f32 * 0.2, t * 2.0, 455);
            let warmth = (-since.max(0.0) * 1.2).exp() * (since >= 0.0) as i32 as f32;
            let col = f.lerp(self.warm, 0.15 + warmth * 0.4).scale(flick);
            if leave > 0.02 {
                let y = g.y as f32 - leave * leave * (14.0 + h * 20.0);
                let x = g.x as f32 + (t * 1.3 + h * 6.0).sin() * leave * 2.0;
                cv.tint(x.round() as i32, y.round() as i32, self.warm, (1.0 - leave) * 0.3);
                cv.puta(x.round() as i32, y.round() as i32, if leave < 0.4 { '▪' } else { '·' }, self.warm.lerp(f, 0.4), sc.a(i) * (1.0 - leave) * night);
            } else {
                sc.put(cv, g, g.x, g.y, col, b, sc.a(i) * k * night);
            }
        }
    }
}
