//! Magma: lava wells up from below and fills the letters, flowing and
//! bubbling, lighting the dark around it. It cools: a crust darkens over
//! it until only the cracks still glow, and the letters are stone in their
//! own colour. At the end the stone crumbles and falls.

use super::kit::gh;
use super::{glow_map, Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Magma {
    tm: Tm,
    glow: Vec<f32>,
    bubbles: Vec<Part>,
    rubble: Vec<Part>,
    fallen: Vec<bool>,
    version: u32,
    rng: Rng,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    Box::new(Magma { tm, glow: glow_map(&sc.text, sc.cols, sc.rows, 9), bubbles: Vec::new(), rubble: Vec::new(), fallen: vec![false; sc.text.glyphs.len()], version: sc.version, rng: Rng::new(sc.seed ^ 0x6d61676d) })
}

/// The crack pattern: thin ridges of a noise field.
fn crack(x: f32, y: f32) -> f32 {
    let n = noise(x * 0.18, y * 0.42, 111);
    let m = noise(x * 0.07 + 9.0, y * 0.16, 112);
    let r = (1.0 - ((n - 0.5).abs() * 9.0)).max(0.0) + (1.0 - ((m - 0.5).abs() * 12.0)).max(0.0) * 0.8;
    r.min(1.0)
}

impl Effect for Magma {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        if sc.version != self.version {
            self.glow = glow_map(&sc.text, sc.cols, sc.rows, 9);
            self.fallen = vec![false; sc.text.glyphs.len()];
            self.version = sc.version;
        }
        // the rise of the lava and the cooling
        let rise = smooth(0.3, tm.enter * 0.7, t);
        let cool = smooth(tm.enter * 0.85, tm.hold * 0.85, t);
        let dark = smooth(0.0, 1.5, t) * (1.0 - smooth(0.7, 1.0, out));
        super::kit::sky(sc, cv, Rgb(10, 6, 6), Rgb(22, 10, 6), dark * 0.6);
        // a lava lake glowing at the bottom while it is hot
        let lake = dark * (1.0 - cool * 0.7);
        let top = sc.rows - 3;
        for x in 0..sc.cols {
            let wave = (noise(x as f32 * 0.08, t * 0.5, 113) * 1.6) as i32;
            for y in (top + wave).max(0)..sc.rows {
                let n = fbm(x as f32 * 0.06 + t * 0.15, y as f32 * 0.4 - t * 0.2, 114, 3);
                cv.tint(x, y, heat(0.25 + n * 0.45), lake * 0.7);
                if n > 0.62 {
                    cv.puta(x, y, '~', heat(0.6 + n * 0.3), lake * 0.6);
                }
            }
            for y in (top - 6).max(0)..top {
                cv.tint(x, y, Rgb(120, 30, 5), lake * 0.08 * (y - top + 7) as f32);
            }
        }
        // the heat around the letters
        let warm = rise * (1.0 - cool * 0.8) * dark;
        if warm > 0.01 {
            for y in 0..sc.rows {
                for x in 0..sc.cols {
                    let v = self.glow[(y * sc.cols + x) as usize];
                    if v > 0.01 {
                        cv.tint(x, y, Rgb(160, 40, 8), v * 0.35 * warm);
                    }
                }
            }
        }

        let stone = Rgb(70, 66, 64);
        let span = (sc.text.y1 - sc.text.y0 + 1).max(1) as f32;
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let h = gh(g, 41);
            // filled from the bottom of the lettering up, with a wavy surface
            let level = rise * 1.15 - 0.08 + (noise(g.x as f32 * 0.1, t * 0.8, 115) - 0.5) * 0.08;
            let my = (sc.text.y1 - g.y) as f32 / span;
            if my > level {
                continue;
            }
            let (x, y) = (g.x as f32, g.y as f32);
            // the flow: a hot texture that crawls
            let flow = fbm(x * 0.09 - t * 0.25, y * 0.25 + t * 0.4, 116, 3);
            let hot = heat(0.55 + flow * 0.45);
            let c = crack(x, y);
            // the crust: dark stone, the wallpaper colour coming through, the
            // cracks the last to cool, pulsing
            let crust = smooth(h * 0.25, 0.6 + h * 0.25, cool) * (1.0 - c * (0.9 - cool * 0.4));
            let rock = stone.lerp(f, 0.55).lerp(sc.pal.bg, 0.15 * h);
            let ember = heat(0.5 + 0.2 * (t * 2.0 + x * 0.1).sin()).scale(0.8 + 0.2 * c);
            let mut col = hot.lerp(rock, crust);
            if cool > 0.5 && c > 0.5 {
                col = rock.lerp(ember, (c - 0.5) * 2.0 * (1.0 - smooth(0.0, 0.5, out)));
            }
            let surf = (level - my) < 0.04 && rise < 1.0;
            let a = sc.a(i) * smooth(0.0, 0.05, level - my + 0.05);
            // the end: the stone splits and falls, bottom up, with dust
            let fall = smooth(0.1 + (1.0 - g.gy) * 0.4 + h * 0.15, 0.3 + (1.0 - g.gy) * 0.4 + h * 0.15, out);
            if fall > 0.0 {
                if let Some(fl) = self.fallen.get_mut(i) {
                    if !*fl {
                        *fl = true;
                        self.rubble.push(Part { x, y, vx: self.rng.range(-3.0, 3.0), vy: self.rng.range(-2.0, 2.0), life: self.rng.range(1.0, 2.0), age: 0.0, ch: g.ch, col: rock });
                    }
                }
                continue;
            }
            let bb = b.map(|b| if cool < 0.5 { hot.scale(0.55) } else { b.lerp(rock.scale(0.5), 0.5) });
            sc.put(cv, g, g.x, g.y, if surf { heat(0.95) } else { col }, bb, a);
            // bubbles rising out of the hot lava
            if cool < 0.6 && surf && self.rng.chance(dt * 0.25) {
                self.bubbles.push(Part { x, y: y - 1.0, vx: self.rng.range(-0.5, 0.5), vy: self.rng.range(-4.0, -2.0), life: self.rng.range(0.4, 0.9), age: 0.0, ch: 'o', col: heat(0.85) });
            }
        }
        for p in &mut self.bubbles {
            p.step(dt, 0.0, 0.5);
        }
        self.bubbles.retain(|p| p.alive());
        for p in &self.bubbles {
            let k = p.fade();
            cv.puta(p.x as i32, p.y as i32, if k > 0.5 { 'o' } else if k > 0.2 { '°' } else { '·' }, p.col, k);
        }
        for p in &mut self.rubble {
            p.step(dt, 30.0, 0.2);
        }
        self.rubble.retain(|p| p.alive() && p.y < sc.rows as f32 + 1.0);
        for p in &self.rubble {
            let k = p.fade();
            let ch = if p.age < 0.15 { p.ch } else if k > 0.5 { '▪' } else { '·' };
            cv.puta(p.x as i32, p.y as i32, ch, p.col, k);
        }
    }
}
