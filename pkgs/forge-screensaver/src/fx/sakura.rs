//! Sakura: a cherry branch at dusk; the wind carries petals across the
//! screen and, one by one, they settle and become the letters. Gusts
//! ripple through them; at the end a strong gust lifts every letter back
//! into petals and blows them away.

use super::kit::gh;
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const PETAL: &[char] = &['•', '°', '◦', '‘', '’', '•', '*'];

struct Sakura {
    tm: Tm,
    petals: Vec<Part>,
    branch: Vec<(f32, f32, f32, f32, f32)>,
    blooms: Vec<(i32, i32, f32)>,
    pink: Rgb,
    deep: Rgb,
    rng: Rng,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x73616b75);
    let pink = Rgb(255, 183, 206).lerp(sc.pal.magenta, 0.25);
    let deep = Rgb(214, 96, 140).lerp(sc.pal.magenta, 0.3);
    // a branch reaching in from the top corner, on the side away from the text
    let right = rng.chance(0.5);
    let (cols, rows) = (sc.cols as f32, sc.rows as f32);
    let mut branch = Vec::new();
    let mut blooms = Vec::new();
    let mut stack: Vec<(f32, f32, f32, f32, u32)> = vec![(if right { cols + 1.0 } else { -1.0 }, rows * 0.04, if right { 3.0 } else { 0.14 }, cols * 0.2, 0u32)];
    while let Some((x, y, ang, len, depth)) = stack.pop() {
        let (x2, y2) = (x + ang.cos() * len, y + ang.sin() * len * 0.5);
        branch.push((x, y, x2, y2, depth as f32));
        if depth < 4 && len > 4.0 {
            let n = if depth == 0 { 3 } else { 2 };
            for k in 0..n {
                let f = rng.range(0.35, 1.0);
                let (bx, by) = (x + (x2 - x) * f, y + (y2 - y) * f);
                let turn = rng.range(0.25, 0.7) * if k % 2 == 0 { 1.0 } else { -1.0 };
                stack.push((bx, by, ang + turn, len * rng.range(0.45, 0.65), depth + 1));
            }
        }
        if depth >= 2 {
            for _ in 0..(len as i32).max(2) {
                let f = rng.f();
                blooms.push(((x + (x2 - x) * f + rng.range(-1.5, 1.5)) as i32, (y + (y2 - y) * f + rng.range(-0.8, 0.8)) as i32, rng.f()));
            }
        }
    }
    let petals = (0..(sc.cols * sc.rows / 45).clamp(30, 600))
        .map(|_| Part { x: rng.range(-cols, 0.0), y: rng.range(0.0, rows), vx: 0.0, vy: 0.0, life: 1e9, age: rng.range(0.0, 10.0), ch: rng.pick(PETAL), col: pink.lerp(deep, rng.f() * 0.6) })
        .collect();
    Box::new(Sakura { tm, petals, branch, blooms, pink, deep, rng })
}

/// The wind: a steady breeze to the right with swirls, stronger in gusts.
fn wind(x: f32, y: f32, t: f32, gust: f32) -> (f32, f32) {
    let a = (noise(x * 0.03 + t * 0.3, y * 0.07, 31) - 0.5) * 2.0;
    let b = (noise(x * 0.03, y * 0.07 - t * 0.25, 32) - 0.5) * 2.0;
    (9.0 + 25.0 * gust + a * 6.0, b * 4.0 + (t * 1.3 + x * 0.05).sin() * 1.5)
}

impl Effect for Sakura {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let dusk = smooth(0.0, 2.5, t) * (1.0 - smooth(0.6, 1.0, out));
        super::kit::sky(sc, cv, sc.pal.bg.lerp(Rgb(30, 18, 38), 0.6), sc.pal.bg.lerp(Rgb(70, 36, 58), 0.5), dusk * 0.8);
        // gusts: a slow swell now and then, and the final one
        let gust = (smooth(0.75, 0.95, noise(t * 0.18, 0.0, 33)) * 0.6 + smooth(0.0, 0.25, out)).min(1.4);

        // the branch: bark drawn thick at the base, thinning to twigs
        let bark = sc.pal.bg.lerp(Rgb(24, 14, 16), 0.7).lerp(self.deep, 0.12);
        for &(x1, y1, x2, y2, d) in &self.branch {
            let sway = (t * 0.8 + d).sin() * 0.25 * d;
            let (x2, y2) = (x2 + sway, y2 + sway * 0.3);
            let n = ((x2 - x1).abs().max((y2 - y1).abs() * 2.0) * 1.5) as i32 + 1;
            let thick = (3.0 - d).max(0.0);
            for k in 0..=n {
                let f = k as f32 / n as f32;
                let (x, y) = (x1 + (x2 - x1) * f, y1 + (y2 - y1) * f);
                let (xi, yi) = (x.round() as i32, y.round() as i32);
                if xi >= sc.text.x0 - 2 && xi <= sc.text.x1 + 2 && yi >= sc.text.y0 - 1 && yi <= sc.text.y1 + 1 {
                    continue;
                }
                let th = thick * (1.0 - f * 0.4);
                for dy in -(th.ceil() as i32)..=(th.ceil() as i32) {
                    let a = (1.0 - (dy.abs() as f32 - th).max(0.0)).clamp(0.0, 1.0);
                    cv.tint(x.round() as i32, (y + dy as f32 * 0.5).round() as i32, bark, dusk * a * 0.95);
                }
                if thick < 1.0 {
                    cv.puta(x.round() as i32, y.round() as i32, slope_char(x2 - x1, (y2 - y1) * 2.0), bark.lerp(Rgb(90, 60, 60), 0.5), dusk * 0.9);
                }
            }
        }
        for &(x, y, k) in &self.blooms {
            let breathe = 0.85 + 0.15 * (t * 1.5 + k * 20.0).sin();
            if x >= sc.text.x0 - 2 && x <= sc.text.x1 + 2 && y >= sc.text.y0 - 1 && y <= sc.text.y1 + 1 {
                continue;
            }
            for (dx, dy, w) in [(0, 0, 1.0), (1, 0, 0.7), (-1, 0, 0.7), (0, -1, 0.45), (0, 1, 0.45)] {
                cv.tint(x + dx, y + dy, self.pink.lerp(self.deep, k * 0.6), dusk * 0.5 * w * breathe);
            }
            let ch = if k > 0.66 { '*' } else if k > 0.33 { '•' } else { '°' };
            cv.puta(x, y, ch, Rgb(255, 235, 242), dusk * (0.6 + 0.3 * k));
        }

        // the drifting petals
        let free = (1.0 - smooth(0.6, 1.0, out)).max(0.0);
        for p in &mut self.petals {
            let (wx, wy) = wind(p.x, p.y, t, gust);
            p.x += wx * dt * (0.6 + 0.4 * hf(p.ch as i32, 0, 1));
            p.y += (wy + 2.0) * dt;
            p.age += dt;
            if p.x > sc.cols as f32 + 2.0 || p.y > sc.rows as f32 + 1.0 {
                p.x = -self.rng.range(1.0, 30.0);
                p.y = self.rng.range(-2.0, sc.rows as f32);
            }
        }
        for p in &self.petals {
            let ch = PETAL[((p.age * 3.0) as usize + p.ch as usize) % PETAL.len()];
            cv.puta(p.x as i32, p.y as i32, ch, p.col, 0.9 * free * smooth(0.0, 1.5, t));
            cv.tint(p.x as i32, p.y as i32, p.col, 0.12 * free);
        }

        // the letters: each one a petal that rides the wind and lands
        let ta = tm.enter * 0.2;
        let span = tm.enter * 0.65;
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let h = gh(g, 7);
            let land = ta + span * (g.gx * 0.55 + h * 0.45);
            let fly = 2.4 + h * 1.2;
            // where it comes from: upwind, swirling
            let k = ((t - (land - fly)) / fly).clamp(0.0, 1.0);
            let gone = smooth(0.05 + g.gx * 0.5, 0.25 + g.gx * 0.5, out + (h - 0.5) * 0.1);
            if k <= 0.0 {
                continue;
            }
            let a = sc.a(i);
            if k < 1.0 {
                let e = ease_out(k);
                let sx = g.x as f32 - (1.0 - e) * (40.0 + h * 60.0);
                let sy = g.y as f32 + (1.0 - e) * ((h * 31.0).sin() * 10.0) + ((1.0 - e) * 9.0 + h * 6.0).sin() * 2.0 * (1.0 - e);
                let ch = PETAL[((t * 4.0) as usize + i) % PETAL.len()];
                cv.puta(sx.round() as i32, sy.round() as i32, ch, self.pink, a * (0.4 + 0.6 * k));
                continue;
            }
            // landed: pink first, settling to the wallpaper colour; gusts
            // ripple through as a wave of colour
            let settle = smooth(0.0, 2.0, t - land);
            let ripple = (smooth(0.0, 0.3, gust) * (0.5 + 0.5 * (g.x as f32 * 0.12 - t * 4.0).sin())).max(0.0);
            let col = self.pink.lerp(f, settle * 0.85).lerp(self.pink, ripple * 0.35);
            if gone > 0.0 {
                // lifted by the last gust
                let e = ease_in(gone);
                let x = g.x as f32 + e * (70.0 + h * 90.0);
                let y = g.y as f32 - e * (8.0 + h * 14.0) + (e * 8.0 + h * 9.0).sin() * 3.0 * e;
                let ch = if gone < 0.08 { g.ch } else { PETAL[(i + (t * 5.0) as usize) % PETAL.len()] };
                cv.puta(x.round() as i32, y.round() as i32, ch, self.pink.lerp(col, 1.0 - gone), a * (1.0 - smooth(0.6, 1.0, gone)));
                continue;
            }
            // now and then a petal rests on a letter for a moment
            let rest = hf(g.x, g.y + ((t * 0.5 + h * 7.0) as i32) * 97, 17);
            if rest > 0.985 && settle >= 1.0 {
                cv.tint(g.x, g.y, col, a);
                cv.puta(g.x, g.y, '•', Rgb(255, 225, 235), a);
                continue;
            }
            let fresh = 1.0 - smooth(0.0, 0.35, t - land);
            let ch = if fresh > 0.5 { PETAL[i % PETAL.len()] } else { g.ch };
            if ch != g.ch {
                cv.tint(g.x, g.y, self.pink.scale(0.8), a * 0.8);
            }
            super::kit::put_as(cv, g, g.x, g.y, ch, col.lerp(Rgb(255, 240, 245), fresh * 0.5), b, a);
        }
    }
}
