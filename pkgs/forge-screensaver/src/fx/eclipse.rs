//! Eclipse: a pale sun behind where the letters will be; the moon slides
//! across it and the sky darkens, stars come out, and at totality the
//! corona flares round the black disc. The letters appear as silhouettes
//! with a rim of light, then fill with colour. A diamond ring flashes as
//! the moon moves on and the daylight bleaches everything away.

use super::kit::gh;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Eclipse {
    tm: Tm,
    stars: Vec<(i32, i32, f32)>,
    sun: Rgb,
    corona: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x65636c69);
    let stars = (0..(sc.cols * sc.rows / 70).max(20)).map(|_| (rng.below(sc.cols.max(1) as usize) as i32, rng.below(sc.rows.max(1) as usize) as i32, rng.f())).collect();
    let sun = Rgb(255, 236, 190).lerp(sc.pal.yellow, 0.2);
    let corona = Rgb(225, 232, 255).lerp(sc.pal.main, 0.12);
    Box::new(Eclipse { tm, stars, sun, corona })
}

impl Effect for Eclipse {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cx, cy) = (sc.text.cx() + 0.5, sc.text.cy() + 0.5);
        let r = (sc.rows as f32 * 0.3).max(4.0);
        // the moon's offset from the sun, in sun radii: in from the left,
        // a slow drift through totality, out to the right
        let total_at = tm.enter * 0.7;
        let d = if t < total_at {
            -2.4 * (1.0 - ease_out(t / total_at))
        } else if out <= 0.0 {
            0.06 * (t - total_at) / (tm.hold - total_at).max(1.0)
        } else {
            0.06 + 2.4 * ease_in(out)
        };
        let (mx, my) = (cx + d * r * 2.0, cy + d * r * 0.35);
        // how much of the sun is hidden, and how dark the sky is
        let cover = (1.0 - d.abs() / 2.0).clamp(0.0, 1.0);
        let dark = smooth(0.6, 0.97, cover);
        let begin = smooth(0.0, 1.2, t) * (1.0 - smooth(0.85, 1.0, out));
        let day = Rgb(70, 92, 128).lerp(sc.pal.blue, 0.2);
        let night = sc.pal.bg.lerp(Rgb(4, 5, 12), 0.6);
        super::kit::sky(sc, cv, day.lerp(night, dark), day.scale(0.8).lerp(night, dark), begin);

        // stars come out in the dark
        for &(x, y, k) in &self.stars {
            let a = (dark - 0.5 - k * 0.3).max(0.0) * 2.0 * begin;
            cv.puta(x, y, if k > 0.85 { '•' } else { '·' }, Rgb(220, 225, 255), a * (0.4 + 0.6 * k));
        }

        // the corona: streamers of pearly light round the disc
        let crown = smooth(0.88, 0.99, cover) * begin;
        let x0 = (cx - r * 6.0) as i32;
        let x1 = (cx + r * 6.0) as i32;
        let y0 = (cy - r * 3.0) as i32;
        let y1 = (cy + r * 3.0) as i32;
        for y in y0.max(0)..=y1.min(sc.rows - 1) {
            for x in x0.max(0)..=x1.min(sc.cols - 1) {
                let (dx, dy) = ((x as f32 + 0.5 - cx) / 2.0, y as f32 + 0.5 - cy);
                let dist = (dx * dx + dy * dy).sqrt() / r;
                let ang = dy.atan2(dx);
                // the sun itself, with darker limbs
                if dist < 1.0 {
                    let (mdx, mdy) = ((x as f32 + 0.5 - mx) / 2.0, y as f32 + 0.5 - my);
                    let in_moon = (mdx * mdx + mdy * mdy).sqrt() / r < 1.0;
                    if !in_moon {
                        let limb = 1.0 - dist * dist * 0.45;
                        cv.tint(x, y, self.sun.scale(limb), begin * (1.0 - dark * 0.3));
                    }
                    continue;
                }
                if crown <= 0.0 {
                    // a soft glow round the bright sun
                    let g = (1.0 - (dist - 1.0) / 1.2).max(0.0);
                    cv.tint(x, y, self.sun, g * g * 0.35 * begin * (1.0 - dark));
                    continue;
                }
                let rays = 0.5 + 0.5 * noise(ang * 5.0, t * 0.15, 411) + 0.6 * (noise(ang * 14.0, t * 0.1, 412) - 0.5);
                let reach = 0.35 + 1.4 * rays * rays;
                let k = ((1.0 - (dist - 1.0) / reach).max(0.0)).powf(1.6) * crown;
                if k > 0.01 {
                    cv.tint(x, y, self.corona, k * 0.75);
                    if k > 0.25 && hf(x, y, 413) > 0.55 {
                        let ch = slope_char(dx, dy * 2.0);
                        cv.puta(x, y, ch, self.corona.lerp(Rgb(255, 255, 255), 0.5), k * 0.6);
                    }
                }
            }
        }
        // the moon: a black disc with a faint earthshine
        for y in ((my - r) as i32 - 1).max(0)..=((my + r) as i32 + 1).min(sc.rows - 1) {
            for x in ((mx - r * 2.0) as i32 - 1).max(0)..=((mx + r * 2.0) as i32 + 1).min(sc.cols - 1) {
                let (dx, dy) = ((x as f32 + 0.5 - mx) / 2.0, y as f32 + 0.5 - my);
                let dist = (dx * dx + dy * dy).sqrt() / r;
                if dist < 1.0 {
                    let (sdx, sdy) = ((x as f32 + 0.5 - cx) / 2.0, y as f32 + 0.5 - cy);
                    let over_sun = (sdx * sdx + sdy * sdy).sqrt() / r < 1.25;
                    let shine = 0.04 + 0.05 * (1.0 - dist);
                    cv.tint(x, y, Rgb(6, 7, 12).lerp(Rgb(60, 70, 90), shine), begin * if over_sun { 1.0 } else { dark * 0.9 });
                }
            }
        }
        // the diamond ring: one bright bead where the last of the sun shows
        let bead = (smooth(0.9, 0.975, cover) * (1.0 - smooth(0.98, 1.0, cover))).max(0.0) * begin;
        if bead > 0.02 {
            let side = if d < 0.0 { 1.0 } else { -1.0 };
            let (bx, by) = (cx + side * r * 2.0 * 0.98, cy - d * r * 0.2);
            for k in 1..14 {
                let f = (1.0 - k as f32 / 14.0).powi(2) * bead;
                cv.puta((bx + k as f32 * 2.0) as i32, by as i32, '─', Rgb(255, 255, 255), f);
                cv.puta((bx - k as f32 * 2.0) as i32, by as i32, '─', Rgb(255, 255, 255), f);
                if k < 6 {
                    cv.puta(bx as i32, by as i32 - k, '│', Rgb(255, 255, 255), f);
                    cv.puta(bx as i32, by as i32 + k, '│', Rgb(255, 255, 255), f);
                }
            }
            for y in (by as i32 - 3)..=(by as i32 + 3) {
                for x in (bx as i32 - 7)..=(bx as i32 + 7) {
                    let dd = (((x as f32 - bx) / 7.0).powi(2) + ((y as f32 - by) / 3.0).powi(2)).sqrt();
                    cv.tint(x, y, Rgb(255, 250, 235), (1.0 - dd).max(0.0) * bead);
                }
            }
            cv.puta(bx as i32, by as i32, '●', Rgb(255, 255, 255), bead);
        }

        // the letters: silhouettes edged by the corona, then their colours
        let after = if t > total_at { 1.0 - smooth(0.0, 0.6, out) } else { 0.0 };
        let show = smooth(0.8, 0.97, cover).max(after);
        if show <= 0.0 {
            return;
        }
        let colour = smooth(total_at + 1.5, total_at + 5.0, t);
        let bleach = smooth(0.2, 0.75, out);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let edge = !g.small && [(-1, 0), (1, 0), (0, -1), (0, 1)].iter().any(|&(dx, dy)| !sc.text.is_glyph(g.x + dx, g.y + dy));
            let rim = if edge { 0.75 - 0.45 * colour } else { 0.0 };
            let sil = Rgb(10, 10, 16);
            let base = sil.lerp(f, colour);
            let shimmer = 0.1 * (t * 1.3 + gh(g, 414) * 6.0).sin();
            let col = base.lerp(self.corona, (rim + shimmer.max(0.0)).min(1.0)).lerp(Rgb(255, 250, 240), bleach);
            let bg = b.map(|b| sil.lerp(b, colour));
            sc.put(cv, g, g.x, g.y, col, bg, sc.a(i) * show * (1.0 - smooth(0.6, 1.0, out)));
        }
    }
}
