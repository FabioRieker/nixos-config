//! Aurora: night over a mountain range; curtains of green and violet light
//! ripple across the sky and the letters glow in their light. At the end
//! the aurora fades and the letters go dark.

use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Aurora {
    tm: Tm,
    stars: Vec<(i32, i32, f32)>,
    far: Vec<f32>,
    near: Vec<f32>,
    green: Rgb,
    cyan: Rgb,
    violet: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x6175726f);
    let rows = sc.rows as f32;
    let far = (0..sc.cols).map(|x| rows * 0.7 - fbm(x as f32 * 0.025, 1.0, 51, 4) * rows * 0.22).collect();
    let near = (0..sc.cols)
        .map(|x| {
            let r = 1.0 - (fbm(x as f32 * 0.018, 5.0, 52, 4) * 2.0 - 1.0).abs();
            rows * 0.86 - r * rows * 0.16
        })
        .collect();
    let stars = (0..(sc.cols * sc.rows / 35).clamp(40, 900))
        .map(|_| (rng.below(sc.cols as usize) as i32, rng.below((sc.rows as f32 * 0.7) as usize) as i32, rng.range(0.2, 1.0)))
        .collect();
    Box::new(Aurora {
        tm,
        stars,
        far,
        near,
        green: sc.pal.green.saturate(1.3).lerp(Rgb(80, 255, 160), 0.4),
        cyan: sc.pal.cyan.saturate(1.2),
        violet: sc.pal.magenta.lerp(Rgb(170, 90, 255), 0.6),
    })
}

impl Effect for Aurora {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let night = smooth(0.0, 2.5, t) * (1.0 - smooth(0.7, 1.0, out));
        let power = smooth(1.0, tm.enter * 0.8, t) * (1.0 - smooth(0.0, 0.7, out));
        let rows = sc.rows as f32;
        let sky_top = sc.pal.bg.lerp(Rgb(4, 8, 22), 0.6);
        let sky_low = sc.pal.bg.lerp(Rgb(14, 22, 40), 0.7);
        // the sky and the light, column by column
        let mut light_at = vec![0f32; sc.cols as usize];
        for x in 0..sc.cols {
            let xf = x as f32;
            // curtain shape: a bright lower edge that folds and drifts
            let fold = (xf * 0.045 + t * 0.12).sin() * 3.0 + fbm(xf * 0.02 + t * 0.05, t * 0.04, 61, 3) * 10.0;
            let base = rows * 0.42 + fold;
            let top = rows * 0.06 + fbm(xf * 0.015, t * 0.06, 62, 2) * rows * 0.15;
            let inten = power * smooth(0.2, 0.62, fbm(xf * 0.012 - t * 0.04, t * 0.05, 63, 3)) * (0.7 + 0.3 * (xf * 0.21 + t * 1.7).sin());
            let ray = hf(x, (t * 2.0) as i32 + x / 7, 64);
            for y in 0..sc.rows {
                let yf = y as f32;
                let sky = sky_top.lerp(sky_low, yf / rows);
                if let Some(c) = cv.at(x, y) {
                    c.bg = sc.pal.bg.lerp(sky, night);
                }
                if yf > base + 1.5 || yf < top || inten < 0.02 {
                    continue;
                }
                // brightest at the lower edge, fading upward
                let h = ((base - yf) / (base - top).max(1.0)).clamp(0.0, 1.0);
                let prof = (1.0 - h).powf(1.6) * smooth(base + 1.5, base - 0.5, yf);
                let v = inten * prof;
                let col = if h < 0.45 { self.green.lerp(self.cyan, h / 0.45 * 0.6) } else { self.cyan.lerp(self.violet, (h - 0.45) / 0.55) };
                cv.tint(x, y, col, (v * 0.7).min(0.75));
                if ray > 0.25 && v > 0.08 {
                    let ch = if v > 0.55 { '│' } else if v > 0.3 { '╎' } else { '┆' };
                    cv.puta(x, y, ch, col, (v * 0.9).min(0.9));
                }
            }
            light_at[x as usize] = inten;
        }
        // stars where the sky is dark
        for &(x, y, b) in &self.stars {
            if let Some(c) = cv.get(x, y) {
                if c.ch == ' ' {
                    let v = b * (0.7 + 0.3 * (t * 1.3 + x as f32).sin()) * night * (1.0 - light_at[x as usize] * 0.8);
                    cv.puta(x, y, if v > 0.7 { '+' } else { '.' }, sc.pal.text, v * 0.8);
                }
            }
        }
        // mountains: a far range, then a near one with snow on the peaks
        let far_col = sc.pal.bg.lerp(Rgb(22, 30, 48), 0.65);
        let near_col = sc.pal.bg.lerp(Rgb(2, 3, 6), 0.5);
        for x in 0..sc.cols {
            let (f, n) = (self.far[x as usize], self.near[x as usize]);
            let lit = light_at[x as usize];
            for y in (f.ceil() as i32).max(0)..sc.rows {
                let c = if (y as f32) >= n { near_col } else { far_col.lerp(self.green.lerp(sc.pal.bg, 0.8), lit * 0.25) };
                if let Some(cell) = cv.at(x, y) {
                    cell.bg = sc.pal.bg.lerp(c, night);
                    cell.ch = ' ';
                }
            }
            let snow = n < rows * 0.75;
            if snow {
                cv.puta(x, n.ceil() as i32, '▀', Rgb(200, 210, 225).lerp(self.green, lit * 0.3), night * 0.55);
            }
        }

        // the letters in the aurora's light
        let ta = smooth(tm.enter * 0.35, tm.enter * 0.9, t) * (1.0 - smooth(0.3, 0.9, out));
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let lit = light_at[(g.x.clamp(0, sc.cols - 1)) as usize];
            let glow = self.green.lerp(self.cyan, g.gy);
            let k = smooth(0.0, 0.3, ta - (1.0 - g.gy) * 0.4 + 0.4);
            sc.put(cv, g, g.x, g.y, f.lerp(glow, lit * 0.35).lerp(Rgb(255, 255, 255), lit * 0.1), b, k * sc.a(i));
        }
    }
}
