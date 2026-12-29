//! Tormenta: heavy clouds roll over a dark sky and the rain comes down.
//! Each lightning strike lights the whole scene for an instant and leaves
//! the letters a little brighter; at the end the downpour washes them away
//! from the top.

use super::kit::gh;
use super::{glow_map, Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Bolt {
    t: f32,
    pts: Vec<(f32, f32)>,
    forks: Vec<Vec<(f32, f32)>>,
}

struct Tormenta {
    tm: Tm,
    bolts: Vec<Bolt>,
    rain: Vec<(f32, f32, f32)>,
    glow: Vec<f32>,
    rng: Rng,
}

fn bolt_path(rng: &mut Rng, x0: f32, y0: f32, x1: f32, y1: f32) -> Vec<(f32, f32)> {
    let mut pts = vec![(x0, y0)];
    let n = ((y1 - y0).abs() / 1.0).max(4.0) as i32;
    let mut x = x0;
    for k in 1..=n {
        let f = k as f32 / n as f32;
        let aim = x0 + (x1 - x0) * f;
        x += (aim - x) * 0.3 + rng.range(-2.2, 2.2);
        pts.push((x, y0 + (y1 - y0) * f));
    }
    pts
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x746f726d);
    let mut bolts = Vec::new();
    // strikes during the entrance, then a few far ones during the hold
    let mut times: Vec<f32> = vec![0.22, 0.42, 0.6, 0.76, 0.9].iter().map(|f| tm.enter * f + rng.range(-0.15, 0.15)).collect();
    let mut tt = tm.enter + rng.range(2.0, 4.0);
    while tt < tm.hold - 1.0 {
        times.push(tt);
        tt += rng.range(3.5, 6.5);
    }
    let top = sc.rows as f32 * 0.12;
    for t in times {
        let target = sc.text.glyphs.get(rng.below(sc.text.glyphs.len())).map(|g| (g.x as f32, g.y as f32 - 1.0)).unwrap_or((rng.range(0.2, 0.8) * sc.cols as f32, sc.rows as f32 * 0.6));
        let x0 = target.0 + rng.range(-25.0, 25.0);
        let pts = bolt_path(&mut rng, x0, top, target.0, target.1);
        let mut forks = Vec::new();
        for _ in 0..rng.below(3) + 1 {
            let k = rng.below(pts.len().max(2) - 1);
            let (fx, fy) = pts[k];
            let len = rng.range(4.0, 12.0);
            let side = rng.range(-1.0, 1.0) * len * 1.6;
            forks.push(bolt_path(&mut rng, fx, fy, fx + side, fy + len));
        }
        bolts.push(Bolt { t, pts, forks });
    }
    let rain = (0..(sc.cols * sc.rows / 22).clamp(80, 1400)).map(|_| (rng.range(0.0, sc.cols as f32 + 20.0), rng.range(-(sc.rows as f32), sc.rows as f32), rng.range(45.0, 75.0))).collect();
    Box::new(Tormenta { tm, bolts, rain, glow: glow_map(&sc.text, sc.cols, sc.rows, 8), rng })
}

impl Effect for Tormenta {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let dark = smooth(0.0, 2.0, t) * (1.0 - smooth(0.75, 1.0, out));
        // the flash: sum of every recent strike
        let mut flash = 0.0f32;
        let mut strikes = 0.0f32;
        for b in &self.bolts {
            let s = t - b.t;
            if s >= 0.0 {
                // a double flicker, then a fast decay
                let f = if s < 0.06 { 1.0 } else if s < 0.1 { 0.3 } else if s < 0.16 { 0.85 } else { (-(s - 0.16) * 6.0).exp() * 0.7 };
                flash = flash.max(f);
                if b.t < tm.enter * 1.05 {
                    strikes += smooth(0.0, 0.2, s);
                }
            }
        }
        let flash_far = flash * if t > tm.enter * 1.05 { 0.5 } else { 1.0 };
        let sky_top = Rgb(8, 10, 16);
        let sky_low = Rgb(18, 22, 32);
        let lit = Rgb(150, 160, 200);
        for y in 0..sc.rows {
            let base = sky_top.lerp(sky_low, y as f32 / sc.rows as f32);
            for x in 0..sc.cols {
                if let Some(c) = cv.at(x, y) {
                    c.bg = sc.pal.bg.lerp(base.lerp(lit, flash_far * 0.35), dark);
                }
            }
        }
        // clouds: rolling noise across the top, lit from inside by the flash
        let cloud_h = sc.rows as f32 * 0.42;
        for y in 0..(cloud_h as i32) {
            let fy = y as f32 / cloud_h;
            for x in 0..sc.cols {
                let n = fbm(x as f32 * 0.025 + t * 0.12, y as f32 * 0.09 - t * 0.02, 41, 4);
                let d = n - fy * 0.55 - 0.18;
                if d <= 0.0 {
                    continue;
                }
                let v = (d * 2.4).min(1.0);
                let col = Rgb(38, 42, 56).lerp(Rgb(70, 76, 96), n).lerp(Rgb(200, 205, 235), flash_far * (0.4 + 0.6 * n));
                cv.tint(x, y, col, v * dark * 0.85);
                let ch = if v > 0.75 { '▓' } else if v > 0.45 { '▒' } else if v > 0.2 { '░' } else { ' ' };
                if ch != ' ' {
                    cv.puta(x, y, ch, col.lerp(Rgb(150, 156, 180), 0.25), v * dark * 0.6);
                }
            }
        }
        // rain: slanted streaks, heavier at the end
        let heavy = 0.6 + 0.4 * smooth(0.0, 0.4, out);
        let n = (self.rain.len() as f32 * heavy) as usize;
        for (k, r) in self.rain.iter_mut().enumerate() {
            r.1 += r.2 * dt;
            r.0 -= r.2 * dt * 0.25;
            if r.1 > sc.rows as f32 {
                r.1 -= sc.rows as f32 + self.rng.range(2.0, 12.0);
                r.0 = self.rng.range(0.0, sc.cols as f32 + 20.0);
            }
            if k < n {
                let a = dark * (0.35 + 0.35 * hf(k as i32, 0, 4)) * (1.0 + flash * 0.8);
                cv.puta(r.0 as i32, r.1 as i32, '╱', Rgb(120, 140, 170).lerp(Rgb(230, 235, 255), flash), a.min(0.9));
            }
        }

        // the letters: each strike leaves them brighter; the flash shows
        // them in white for a moment
        let reveal = (strikes / 4.0).min(1.0);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let h = gh(g, 3);
            // washed away from the top down, streaking
            let wash = smooth(g.gy * 0.6 + h * 0.15, g.gy * 0.6 + h * 0.15 + 0.3, out * 1.1);
            let a = sc.a(i) * (reveal * 0.85 + flash * 0.9).min(1.0) * (1.0 - wash) * dark.max(0.2);
            let col = f.lerp(Rgb(235, 240, 255), (flash * 0.8).min(0.8));
            let dy = (wash * 4.0) as i32;
            sc.put(cv, g, g.x, g.y + dy, col, b, a);
            if wash > 0.05 && wash < 0.9 && hf(g.x, (t * 8.0) as i32, 5) > 0.8 {
                cv.puta(g.x, g.y + dy + 1, '╎', f, 0.5 * (1.0 - wash));
            }
        }
        // light from the letters on the clouds and the rain around them
        if reveal > 0.0 && out < 1.0 {
            for y in 0..sc.rows {
                for x in 0..sc.cols {
                    let v = self.glow[(y * sc.cols + x) as usize];
                    if v > 0.02 && !sc.text.is_glyph(x, y) {
                        cv.tint(x, y, sc.pal.main, v * 0.12 * reveal * (1.0 - out));
                    }
                }
            }
        }

        // the bolts themselves: bright for a moment, then an afterimage
        for b in &self.bolts {
            let s = t - b.t;
            if !(0.0..0.45).contains(&s) {
                continue;
            }
            let a = if s < 0.16 { 1.0 } else { (1.0 - (s - 0.16) / 0.29).max(0.0) * 0.5 };
            let core = Rgb(250, 250, 255);
            let halo = Rgb(150, 170, 255).lerp(sc.pal.cyan, 0.3);
            for w in b.pts.windows(2) {
                cv.line(w[0], w[1], 1.0, core, a, &|_, _| true);
                cv.tint(w[0].0 as i32 - 1, w[0].1 as i32, halo, a * 0.3);
                cv.tint(w[0].0 as i32 + 1, w[0].1 as i32, halo, a * 0.3);
            }
            for fk in &b.forks {
                for w in fk.windows(2) {
                    cv.line(w[0], w[1], 1.0, halo, a * 0.7, &|_, _| true);
                }
            }
            // the impact
            if let Some(&(x, y)) = b.pts.last() {
                for k in 0..12 {
                    let ang = k as f32 / 12.0 * std::f32::consts::TAU;
                    let r = 2.0 + s * 18.0;
                    cv.puta((x + ang.cos() * r) as i32, (y + ang.sin() * r * 0.5) as i32, '·', halo, a * 0.6);
                }
            }
        }
    }
}
