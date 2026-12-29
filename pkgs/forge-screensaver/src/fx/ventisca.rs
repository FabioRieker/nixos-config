//! Ventisca: a snowstorm. The flakes that hit the letters stick, and the
//! letters build up out of snow, white first and then their own colour
//! under caps of snow; drifts pile at the bottom. At the end the wind
//! rises and blows the letters off, flake by flake.

use super::kit::gh;
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const FLAKE: &[char] = &['·', '•', '*', '.', '°'];

struct Ventisca {
    tm: Tm,
    snow: Vec<(f32, f32, f32, u8)>,
    blown: Vec<Part>,
    rng: Rng,
    spawned: Vec<bool>,
    version: u32,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x76656e74);
    let snow = (0..(sc.cols * sc.rows / 14).clamp(80, 2200))
        .map(|k| (rng.range(0.0, sc.cols as f32), rng.range(0.0, sc.rows as f32), rng.range(0.3, 1.0), (k as usize % FLAKE.len()) as u8))
        .collect();
    Box::new(Ventisca { tm, snow, blown: Vec::new(), rng, spawned: vec![false; sc.text.glyphs.len()], version: sc.version })
}

impl Effect for Ventisca {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        if sc.version != self.version {
            self.spawned = vec![false; sc.text.glyphs.len()];
            self.version = sc.version;
        }
        let storm = smooth(0.0, 2.0, t) * (1.0 - smooth(0.8, 1.0, out));
        // the wind: strong in the entrance, calm in the hold, a gale at the end
        let calm = smooth(tm.enter * 0.8, tm.enter * 1.2, t) * (1.0 - smooth(0.0, 0.2, out));
        let wind = 34.0 * (1.0 - calm) + 6.0 * calm + 40.0 * smooth(0.0, 0.3, out);
        let density = 1.0 - calm * 0.55;
        super::kit::sky(sc, cv, Rgb(20, 26, 36), Rgb(40, 48, 62), storm * 0.55);
        // a white haze when the storm is thick
        let haze = (1.0 - calm) * storm * 0.12;
        if haze > 0.01 {
            for y in 0..sc.rows {
                for x in 0..sc.cols {
                    let n = noise(x as f32 * 0.04 - t * wind * 0.04, y as f32 * 0.12, 101);
                    cv.tint(x, y, Rgb(200, 210, 225), haze * n);
                }
            }
        }
        // drifts along the bottom, growing through the scene
        let grow = smooth(0.0, tm.hold, t) * (1.0 - smooth(0.2, 0.9, out));
        for x in 0..sc.cols {
            let hgt = (fbm(x as f32 * 0.03, 1.0, 102, 3) * 3.5 + 0.5) * grow;
            let full = hgt.floor() as i32;
            for k in 0..full {
                cv.tint(x, sc.rows - 1 - k, Rgb(205, 215, 230), storm * 0.75);
            }
            let part = hgt - full as f32;
            let ch = ['▁', '▂', '▃', '▄', '▅', '▆', '▇'][((part * 6.99) as usize).min(6)];
            if part > 0.1 {
                cv.puta(x, sc.rows - 1 - full, ch, Rgb(215, 225, 238), storm * 0.75);
            }
        }
        // the flakes
        let n = (self.snow.len() as f32 * density) as usize;
        for (k, s) in self.snow.iter_mut().enumerate() {
            let w = wind * s.2 * (0.8 + 0.4 * noise(s.1 * 0.1, t * 0.5, 103));
            s.0 += w * dt;
            s.1 += (6.0 + 6.0 * s.2) * dt * 0.5 + (t * 2.0 + k as f32).sin() * dt * 1.5;
            if s.0 > sc.cols as f32 + 1.0 {
                s.0 -= sc.cols as f32 + self.rng.range(1.0, 6.0);
            }
            if s.1 > sc.rows as f32 {
                s.1 -= sc.rows as f32;
            }
            if k < n {
                let streak = if w > 25.0 && s.2 > 0.7 { '-' } else { FLAKE[s.3 as usize] };
                cv.puta(s.0 as i32, s.1 as i32, streak, Rgb(230, 236, 245), storm * (0.3 + 0.6 * s.2));
            }
        }

        // the letters: built of snow, then their colour shows under it
        let pal_snow = Rgb(236, 242, 250);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let h = gh(g, 31);
            // the bottom of each letter gathers snow first
            let at = tm.enter * (0.15 + 0.55 * (h * 0.6 + (1.0 - g.gy) * 0.4));
            let k = smooth(at, at + 0.9, t);
            if k <= 0.0 {
                continue;
            }
            let thaw = smooth(tm.enter * 0.75, tm.enter * 1.25, t);
            // the gale peels them off, left first
            let off_at = 0.05 + g.gx * 0.45 + h * 0.15;
            let blown = out > off_at;
            if blown {
                if let Some(s) = self.spawned.get_mut(i) {
                    if !*s {
                        *s = true;
                        for _ in 0..2 {
                            self.blown.push(Part { x: g.x as f32, y: g.y as f32, vx: self.rng.range(25.0, 55.0), vy: self.rng.range(-6.0, 3.0), life: self.rng.range(0.8, 1.8), age: 0.0, ch: g.ch, col: f.lerp(pal_snow, 0.6) });
                        }
                    }
                }
                continue;
            }
            let a = sc.a(i) * k;
            let ch = if k < 0.6 { FLAKE[i % FLAKE.len()] } else { g.ch };
            let col = pal_snow.lerp(f, thaw * 0.85);
            super::kit::put_as(cv, g, g.x, g.y, ch, col, b.map(|b| pal_snow.scale(0.6).lerp(b, thaw)), a);
            // a cap of snow on the top edges
            if thaw > 0.0 && !sc.text.is_glyph(g.x, g.y - 1) && !g.small {
                let cap = thaw * (0.6 + 0.4 * h);
                cv.puta(g.x, g.y - 1, if h > 0.5 { '▄' } else { '▂' }, pal_snow, a * cap * 0.9);
            }
        }
        for p in &mut self.blown {
            p.step(dt, -2.0, 0.4);
        }
        self.blown.retain(|p| p.alive());
        for p in &self.blown {
            let k = p.fade();
            let ch = if p.age < 0.08 { p.ch } else { FLAKE[(p.x as usize) % FLAKE.len()] };
            cv.puta(p.x as i32, p.y as i32, ch, p.col.lerp(pal_snow, 1.0 - k), k);
        }
    }
}
