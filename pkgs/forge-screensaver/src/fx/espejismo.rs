//! Espejismo: a desert at the hot end of the day, the sun low over the
//! horizon. The letters swim up out of the heat haze, wavering, with their
//! upside-down mirage shimmering in the sand below. In the hold the air
//! settles to a slow ripple; at the end the heat rises again and the
//! letters melt back into the haze.

use super::kit::gh;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Espejismo {
    tm: Tm,
    sun: Rgb,
    sand: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let sun = Rgb(255, 210, 140).lerp(sc.pal.yellow, 0.2);
    let sand = Rgb(150, 100, 60).lerp(sc.pal.main, 0.15);
    Box::new(Espejismo { tm, sun, sand })
}

impl Effect for Espejismo {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let horizon = (sc.text.y1 + 2).min(rows - 3).max(rows / 3);
        let begin = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));
        let heat = 1.0 - smooth(tm.enter * 0.3, tm.enter, t) * 0.85 + smooth(0.0, 0.6, out) * 1.2;

        // the sky: warm at the horizon, dusky above; the sun low and wide
        let top = Rgb(40, 34, 58).lerp(sc.pal.bg, 0.3);
        let low = Rgb(200, 120, 80).lerp(sc.pal.red, 0.15);
        let (sx, sy, sr) = (sc.text.cx() + cols as f32 * 0.22, horizon as f32 - 3.0, (rows as f32 * 0.12).max(3.0));
        for y in 0..horizon {
            let k = (y as f32 / horizon as f32).powf(1.6);
            for x in 0..cols {
                // rows near the ground waver with the heat
                let wav = (noise(x as f32 * 0.05, y as f32 * 0.6 - t * 1.5, 461) - 0.5) * heat * 0.25 * k;
                let mut c = top.lerp(low, (k + wav).clamp(0.0, 1.0));
                let d = (((x as f32 - sx) / 2.0).powi(2) + (y as f32 - sy).powi(2)).sqrt() / sr;
                if d < 1.0 {
                    c = c.lerp(self.sun, 0.85);
                } else {
                    c = c.lerp(self.sun, (1.0 - (d - 1.0) / 3.0).max(0.0).powi(2) * 0.35);
                }
                cv.tint(x, y, c, begin);
            }
        }
        // the sand, with ripples and the heat haze lying on it
        for y in horizon..rows {
            let k = (y - horizon) as f32 / (rows - horizon).max(1) as f32;
            for x in 0..cols {
                let r = noise(x as f32 * 0.06 + (y as f32 * 0.7).sin() * 0.5, y as f32 * 0.9, 462);
                let c = self.sand.scale(0.55 + 0.35 * k).lerp(low, (1.0 - k).powi(3) * 0.45);
                cv.tint(x, y, c, begin);
                if r > 0.62 {
                    cv.puta(x, y, if r > 0.72 { '~' } else { '-' }, c.lerp(Rgb(255, 230, 190), 0.25), begin * 0.5);
                }
            }
        }
        for x in 0..cols {
            let n = noise(x as f32 * 0.1, t * 0.8, 463);
            cv.puta(x, horizon, if n > 0.5 { '─' } else { '═' }, low.lerp(self.sun, 0.5), begin * 0.5);
        }

        // the letters and their mirage
        let come = smooth(tm.enter * 0.15, tm.enter * 0.85, t);
        if come <= 0.0 {
            return;
        }
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let h = gh(g, 464);
            let row = g.y as f32;
            let shift = ((row * 0.9 + t * 5.0).sin() * 1.6 + (noise(row * 0.4, t * 2.0, 465) - 0.5) * 3.0) * heat;
            // rows flicker in and out while the air is hot
            let band = noise(row * 0.5, t * 3.0, 466);
            let vis = (come * 1.6 - 0.6 + band * 0.6).clamp(0.0, 1.0) * (1.0 - smooth(0.2 + h * 0.4, 0.5 + h * 0.4, out));
            let col = f.lerp(low, 0.15 * heat).lerp(self.sun, 0.1);
            let a = sc.a(i) * vis * begin;
            let x = (g.x as f32 + shift).round() as i32;
            sc.put(cv, g, x, g.y, col, b, a);
            // the reflection, upside down and broken up by the haze
            let ry = 2 * horizon - g.y;
            if ry > horizon && ry < rows {
                let rshift = ((ry as f32 * 1.3 - t * 6.0).sin() * 2.2 + (noise(ry as f32 * 0.6, t * 2.5, 467) - 0.5) * 4.0) * (0.5 + heat);
                let fade = 1.0 - (ry - horizon) as f32 / (sc.text.y1 - sc.text.y0 + 2).max(1) as f32;
                let rc = col.lerp(low.lerp(self.sun, 0.4), 0.45);
                if noise(ry as f32 * 0.8, t * 4.0 + h, 468) > 0.3 {
                    cv.puta((g.x as f32 + rshift).round() as i32, ry, super::kit::flip_v(g.ch), rc, a * 0.4 * fade.max(0.0));
                }
            }
        }
    }
}
