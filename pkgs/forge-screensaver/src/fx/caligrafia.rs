//! Caligrafía: an illuminated page. Faint ruled lines appear, then a broad
//! gold nib writes the letters stroke by stroke, the fresh ink glistening
//! before it dries. A flourish loops in under the word and ends in small
//! diamonds. In the hold light glances across the gilding; at the end
//! the flourish unwinds and the gold leaf flakes away.

use super::kit::{gh, pen_at, pen_path};
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Caligrafia {
    tm: Tm,
    path: Vec<(f32, f32, f32)>,
    reveal: Vec<f32>,
    version: u32,
    write: (f32, f32),
    gold: Rgb,
    ink: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let write = (tm.enter * 0.15, tm.enter * 0.65);
    let (path, reveal) = pen_path(&sc.text, write.0, write.1, 1.5);
    let gold = Rgb(232, 190, 100).lerp(sc.pal.yellow, 0.25);
    let ink = Rgb(40, 30, 26);
    Box::new(Caligrafia { tm, path, reveal, version: sc.version, write, gold, ink })
}

impl Caligrafia {
    /// The flourish under the word: a long curve with a loop, as points
    /// from 0 to 1 along it.
    fn flourish(&self, sc: &Scene, u: f32) -> (f32, f32) {
        let (x0, x1) = (sc.text.x0 as f32 - 4.0, sc.text.x1 as f32 + 4.0);
        let base = sc.text.y1 as f32 + 2.5;
        let x = x0 + (x1 - x0) * u;
        // a swash that swells and thins along the word
        let y = base + (u * 6.28318 * 1.5).sin() * 1.6 * (1.0 - u * 0.6) + (1.0 - u) * (1.0 - u) * 1.2;
        (x, y)
    }
}

impl Effect for Caligrafia {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        if sc.version != self.version {
            // the clock changed: the new digits are written at once
            let (path, reveal) = pen_path(&sc.text, t - 0.5, 0.6, 0.2);
            self.path = path;
            self.reveal = reveal;
            self.version = sc.version;
        }
        let begin = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));
        // the page: deep vellum-dark with a soft vignette
        let (cx, cy) = (sc.text.cx(), sc.text.cy());
        for y in 0..sc.rows {
            for x in 0..sc.cols {
                let d = (((x as f32 - cx) / sc.cols as f32 * 1.4).powi(2) + ((y as f32 - cy) / sc.rows as f32 * 1.4).powi(2)).sqrt();
                let grain = fbm(x as f32 * 0.15, y as f32 * 0.3, 531, 3);
                let c = Rgb(34, 24, 30).lerp(Rgb(14, 10, 14), d.min(1.0)).lerp(Rgb(60, 44, 40), grain * 0.15).lerp(sc.pal.bg, 0.2);
                cv.tint(x, y, c, begin);
            }
        }
        // ruled lines: cap height, waist and baseline
        let rule = smooth(0.2, 1.5, t) * (1.0 - smooth(0.0, 0.4, out));
        let (rx0, rx1) = (sc.text.x0 - 8, sc.text.x1 + 8);
        for &(y, k) in &[(sc.text.y0 - 1, 0.5), (sc.text.y1 + 1, 0.8)] {
            for x in rx0..=rx1 {
                let edge = 1.0 - (((x - rx0).min(rx1 - x)) as f32 / 10.0).min(1.0);
                cv.puta(x, y, '─', self.gold.scale(0.5), rule * k * 0.35 * (1.0 - edge));
            }
        }

        // the letters, in gold, as the nib passes; wet ink shines
        let glance = (t * 0.25).fract() * 1.6 - 0.3;
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let at = *self.reveal.get(i).unwrap_or(&self.write.1);
            let k = smooth(at, at + 0.15, t);
            if k <= 0.0 {
                continue;
            }
            let h = gh(g, 532);
            let flake = smooth(0.2 + h * 0.5, 0.35 + h * 0.5, out);
            let wet = (-(t - at).max(0.0) * 1.8).exp();
            let shine = (1.0 - ((g.gx - glance) * 6.0 + g.gy * 1.5).abs()).max(0.0) * smooth(tm.enter, tm.enter + 1.0, t);
            let col = f.lerp(self.gold, 0.55).lerp(Rgb(255, 250, 225), wet * 0.6 + shine * 0.45);
            let bg = b.map(|b| b.lerp(self.ink, 0.4));
            if flake > 0.05 {
                let dy = flake * flake * (4.0 + h * 8.0);
                let ch = if h > 0.6 { '◆' } else if h > 0.3 { '•' } else { '·' };
                super::kit::put_as(cv, g, g.x, (g.y as f32 + dy).round() as i32, if flake < 0.3 { g.ch } else { ch }, col, bg, sc.a(i) * (1.0 - flake) * begin);
            } else {
                sc.put(cv, g, g.x, g.y, col, bg, sc.a(i) * k * begin);
            }
        }
        // the nib, a little gold wedge with a fresh drop under it
        if let Some((x, y)) = pen_at(&self.path, t) {
            cv.tint(x.round() as i32, y.round() as i32, self.gold, 0.4 * begin);
            cv.puta(x.round() as i32 + 1, y.round() as i32 - 1, '◢', Rgb(255, 240, 200), begin);
        }

        // the flourish: drawn after the word, unwound at the end
        let fl_in = smooth(self.write.0 + self.write.1, tm.enter * 0.95, t);
        let fl_out = smooth(0.0, 0.5, out);
        let n = ((sc.text.x1 - sc.text.x0) as f32 * 2.5) as i32 + 40;
        let mut prev = self.flourish(sc, 0.0);
        for s in 1..=n {
            let u = s as f32 / n as f32;
            if u > fl_in || u < fl_out {
                prev = self.flourish(sc, u);
                continue;
            }
            let p = self.flourish(sc, u);
            // thick and thin, like a broad nib held at an angle
            let (dx, dy) = (p.0 - prev.0, (p.1 - prev.1) * 2.0);
            let thick = ((dx - dy) / (dx.hypot(dy) + 1e-3)).abs();
            let ch = if thick > 0.85 { '━' } else { slope_char(dx, dy) };
            cv.puta(p.0.round() as i32, p.1.round() as i32, ch, self.gold.lerp(Rgb(255, 245, 210), 0.2), begin * (0.55 + 0.45 * thick));
            prev = p;
        }
        if fl_in >= 1.0 && fl_out <= 0.0 {
            let (ax, ay) = self.flourish(sc, 1.0);
            for (x, y) in [(ax + 2.0, ay), (sc.text.x0 as f32 - 7.0, sc.text.y1 as f32 + 2.5)] {
                cv.puta(x.round() as i32, y.round() as i32, '◆', self.gold.lerp(Rgb(255, 255, 255), 0.3), begin);
            }
        }
    }
}
