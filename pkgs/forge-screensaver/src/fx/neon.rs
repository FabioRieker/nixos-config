//! Neón: a rainy street at night. A neon sign stutters on letter by letter
//! and buzzes; the wet ground below mirrors it, broken by ripples. At the
//! end the power fails and the sign dies, leaving only the rain.

use super::{glow_map, Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct DropR {
    x: f32,
    y: f32,
    v: f32,
}

struct Neon {
    tm: Tm,
    rain: Vec<DropR>,
    ripples: Vec<(f32, f32, f32)>,
    glow: Vec<f32>,
    ground: i32,
    rng: Rng,
    tube: Rgb,
    halo: Rgb,
    slots: usize,
    skyline: Vec<i32>,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x6e656f6e);
    let rain = (0..(sc.cols * sc.rows / 40).clamp(60, 900))
        .map(|_| DropR { x: rng.range(0.0, sc.cols as f32), y: rng.range(-(sc.rows as f32), sc.rows as f32), v: rng.range(38.0, 62.0) })
        .collect();
    let glow = glow_map(&sc.text, sc.cols, sc.rows, 7);
    let ground = (sc.text.y1 + 2).min(sc.rows - 2);
    // neon: the wallpaper's accents pushed to full saturation
    let tube = sc.pal.magenta.saturate(1.6).readable(sc.pal.bg, 7.0);
    let halo = sc.pal.cyan.saturate(1.5);
    let slots = sc.text.glyphs.iter().map(|g| g.slot as usize + 1).max().unwrap_or(1);
    let mut skyline = Vec::new();
    let mut x = 0;
    while x < sc.cols {
        let w = rng.range(5.0, 16.0) as i32;
        let h = (rng.range(0.15, 0.5) * ground as f32) as i32;
        for _ in 0..w {
            skyline.push(h);
        }
        x += w;
    }
    Box::new(Neon { tm, rain, ripples: Vec::new(), glow, ground, rng, tube, halo, slots, skyline })
}

impl Neon {
    /// How lit letter `slot` is at time t (stutters on, buzzes, dies).
    fn lit(&self, slot: usize, t: f32) -> f32 {
        let tm = self.tm;
        let on_at = tm.enter * (0.25 + 0.55 * slot as f32 / self.slots.max(1) as f32);
        let k = t - on_at;
        if k < 0.0 {
            return 0.0;
        }
        let stutter = if k < 0.7 { if hf((k * 22.0) as i32, slot as i32, 5) > 0.45 { 1.0 } else { 0.05 } } else { 1.0 };
        let buzz = if hf((t * 14.0) as i32, slot as i32, 8) > 0.985 { 0.35 } else { 1.0 };
        let off_at = tm.hold + (tm.len - tm.hold) * (0.15 + 0.55 * hf(slot as i32, 1, 3));
        let dying = if t > off_at - 1.2 {
            if t > off_at {
                0.0
            } else if hf((t * 18.0) as i32, slot as i32, 7) > 0.5 {
                1.0
            } else {
                0.1
            }
        } else {
            1.0
        };
        stutter * buzz * dying
    }
}

impl Effect for Neon {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let night = smooth(0.0, 2.0, t);
        let ground = self.ground;
        // buildings far away, a few lit windows
        let bld = sc.pal.bg.lerp(Rgb(30, 34, 52), 0.5);
        for x in 0..sc.cols {
            let h = self.skyline.get(x as usize).copied().unwrap_or(0);
            for y in (ground - h).max(0)..ground {
                cv.tint(x, y, bld, night * 0.8);
                let hw = hash(x / 2, y, 77);
                if x % 3 != 0 && y % 2 == 0 && hw % 7 == 0 {
                    let on = hf(x / 2, y, (t / 6.0) as u32) > 0.3;
                    if on {
                        cv.puta(x, y, '▪', Rgb(210, 170, 90).lerp(bld, 0.55), night * 0.6);
                    }
                }
            }
        }
        // wet street
        let street = sc.pal.bg.lerp(Rgb(20, 26, 40), 0.6);
        for y in ground..sc.rows {
            for x in 0..sc.cols {
                cv.tint(x, y, street, night * 0.9);
            }
        }
        // light per letter
        let mut lit = vec![0f32; self.slots + 1];
        for (s, l) in lit.iter_mut().enumerate() {
            *l = self.lit(s, t);
        }
        let sign = lit.iter().sum::<f32>() / lit.len() as f32;
        // halo on the wall
        for y in 0..ground {
            for x in 0..sc.cols {
                let g = self.glow[(y * sc.cols + x) as usize];
                if g > 0.0 {
                    cv.tint(x, y, self.tube.lerp(self.halo, 0.3), g * 0.32 * sign);
                }
            }
        }
        // the sign
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let l = lit[(g.slot as usize).min(self.slots)];
            let core = self.tube.lerp(Rgb(255, 235, 250), 0.35);
            let (f, b) = if g.small {
                (self.halo.lerp(sc.pal.text, 0.4), None)
            } else {
                match (g.fg, g.bg) {
                    (crate::font::Role::Shade, _) => (self.halo.scale(0.8), None),
                    (_, crate::font::Role::Shade) => (core, Some(self.halo.scale(0.6))),
                    _ => (core, None),
                }
            };
            let off = Rgb(40, 32, 44);
            let fc = off.lerp(f, l);
            sc.put(cv, g, g.x, g.y, fc, b.map(|b| off.lerp(b, l)), sc.a(i) * night);
            // reflection in the puddles, wavering
            let ry = 2 * ground - g.y - 1;
            if ry >= ground && ry < sc.rows {
                let wob = (noise(ry as f32 * 0.7, t * 1.6, 3) - 0.5) * 3.0;
                let rx = g.x + wob.round() as i32;
                let depth = (ry - ground) as f32 / (sc.rows - ground).max(1) as f32;
                let ch = match g.ch {
                    '▀' => '▄',
                    '▄' => '▀',
                    '╗' => '╝',
                    '╔' => '╚',
                    '╝' => '╗',
                    '╚' => '╔',
                    c => c,
                };
                let hz = hf(rx, ry, (t * 8.0) as u32);
                if hz > 0.18 {
                    cv.puta(rx, ry, ch, fc.lerp(street, 0.45 + depth * 0.4), night * l * (0.85 - depth * 0.5));
                }
            }
        }

        // rain: fast thin streaks, splashing on the street
        let rain_a = smooth(0.0, 3.0, t) * (1.0 - smooth(0.85, 1.0, out));
        let rc = Rgb(140, 160, 200).lerp(sc.pal.blue, 0.3);
        for d in &mut self.rain {
            d.y += d.v * dt;
            d.x += d.v * 0.08 * dt;
            let stop = ground as f32 + hf(d.x as i32, 0, 9) * (sc.rows - ground) as f32;
            if d.y > stop {
                if self.ripples.len() < 300 && self.rng.chance(0.5) {
                    self.ripples.push((d.x, stop, t));
                }
                d.y = -self.rng.range(1.0, 10.0);
                d.x = self.rng.range(-5.0, sc.cols as f32);
            }
            let (x, y) = (d.x as i32, d.y as i32);
            // lit by the sign when it passes in front
            let gl = if y >= 0 && y < sc.rows && x >= 0 && x < sc.cols { self.glow[(y * sc.cols + x) as usize] } else { 0.0 };
            let c = rc.lerp(self.tube, gl * sign * 0.7);
            cv.puta(x, y, '╲', c, rain_a * 0.55);
            cv.puta(x - 1, y - 1, '╲', c, rain_a * 0.22);
        }
        self.ripples.retain(|r| t - r.2 < 0.45);
        for &(x, y, t0) in &self.ripples {
            let k = (t - t0) / 0.45;
            let (x, y) = (x as i32, y as i32);
            if k < 0.4 {
                cv.puta(x, y, '.', rc, rain_a * 0.7);
            } else {
                cv.puta(x - 1, y, '˙', rc, rain_a * 0.4 * (1.0 - k));
                cv.puta(x + 1, y, '˙', rc, rain_a * 0.4 * (1.0 - k));
            }
        }
    }
}
