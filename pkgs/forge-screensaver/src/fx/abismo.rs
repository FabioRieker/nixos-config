//! Abismo: the deep sea. Faint light falls from far above, marine snow
//! drifts down, and glowing jellyfish pulse their way through the dark.
//! Plankton gathers and lights up as the letters, its glow rolling in
//! slow waves; at the end the lights go out and it all sinks away.

use super::kit::gh;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Jelly {
    x: f32,
    y: f32,
    w: f32,
    phase: f32,
    vx: f32,
    col: Rgb,
}

struct Abismo {
    tm: Tm,
    jellies: Vec<Jelly>,
    snow: Vec<(f32, f32, f32)>,
    glow: Rgb,
    deep: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x61627973);
    let glow = sc.pal.cyan.lerp(Rgb(80, 255, 220), 0.5);
    let tones = [glow, sc.pal.magenta.lerp(Rgb(220, 120, 255), 0.5), sc.pal.blue.lerp(Rgb(120, 170, 255), 0.5)];
    let n = ((sc.cols as f32 / 45.0) as usize).clamp(3, 9);
    let jellies = (0..n)
        .map(|k| {
            let side = k as f32 / n as f32;
            Jelly {
                x: (side + rng.range(-0.04, 0.04)) * sc.cols as f32 + 6.0,
                y: sc.rows as f32 + rng.range(4.0, 25.0),
                w: rng.range(4.0, 9.0),
                phase: rng.range(0.0, 6.28),
                vx: rng.range(-1.0, 1.0),
                col: tones[k % 3],
            }
        })
        .collect();
    let snow = (0..(sc.cols * sc.rows / 60).clamp(30, 600)).map(|_| (rng.range(0.0, sc.cols as f32), rng.range(0.0, sc.rows as f32), rng.f())).collect();
    Box::new(Abismo { tm, jellies, snow, glow, deep: sc.pal.bg.lerp(Rgb(0, 4, 12), 0.7) })
}

impl Effect for Abismo {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let water = smooth(0.0, 2.5, t) * (1.0 - smooth(0.8, 1.0, out));
        super::kit::sky(sc, cv, Rgb(6, 22, 40).lerp(self.deep, 0.3), self.deep, water * 0.9);
        // light from far above, wavering rays
        for x in 0..cols {
            let ray = smooth(0.55, 0.8, noise(x as f32 * 0.04 + t * 0.03, t * 0.05, 161));
            if ray <= 0.0 {
                continue;
            }
            let reach = rows as f32 * 0.6;
            for y in 0..(reach as i32) {
                cv.tint(x + (y as f32 * 0.25) as i32, y, Rgb(60, 120, 150), water * ray * 0.12 * (1.0 - y as f32 / reach));
            }
        }
        // marine snow
        for s in &mut self.snow {
            s.1 += dt * (0.6 + s.2 * 0.8);
            s.0 += (t * 0.3 + s.2 * 10.0).sin() * dt * 0.4;
            if s.1 > rows as f32 {
                s.1 = 0.0;
            }
            cv.puta(s.0 as i32, s.1 as i32, if s.2 > 0.8 { '•' } else { '·' }, Rgb(120, 150, 160), water * (0.15 + 0.25 * s.2));
        }
        // the jellyfish: a pulsing bell and trailing tentacles; each pulse
        // pushes it up a little
        let mut lights: Vec<(f32, f32, Rgb, f32)> = Vec::new();
        let sink = smooth(0.2, 1.0, out);
        for j in &mut self.jellies {
            let p = (t * 1.3 + j.phase).sin();
            let push = (p.max(0.0)).powi(3);
            j.y -= dt * (0.8 + push * 3.5) * (1.0 - sink) - dt * sink * 6.0;
            j.x += dt * (j.vx + (t * 0.2 + j.phase).sin() * 0.8);
            if j.y < -12.0 {
                j.y = rows as f32 + 10.0;
            }
            let w = j.w * (1.0 - push * 0.25);
            let (cx, cy) = (j.x, j.y);
            let lit = water * (0.7 + 0.3 * p) * (1.0 - sink * 0.7);
            lights.push((cx, cy, j.col, lit));
            // the bell: rows of shrinking width, brightest at the rim
            for k in 0..3 {
                let rw = w * [0.55, 0.9, 1.0][k];
                let y = cy as i32 - 2 + k as i32;
                for x in (cx - rw) as i32..=(cx + rw) as i32 {
                    let edge = ((x as f32 - cx).abs() / rw.max(0.5)).min(1.0);
                    let ch = if k == 0 { '▄' } else if k == 2 { if edge > 0.8 { '◡' } else { '▀' } } else { '█' };
                    let a = lit * (0.25 + 0.45 * edge + if k == 2 { 0.2 } else { 0.0 });
                    cv.puta(x, y, ch, j.col.lerp(Rgb(255, 255, 255), edge * 0.25), a * 0.8);
                }
            }
            // tentacles, waving, trailing behind the motion
            let nt = (w as i32).clamp(2, 5);
            for k in 0..nt {
                let bx = cx - w * 0.7 + (k as f32 + 0.5) / nt as f32 * w * 1.4;
                let len = 6.0 + (k % 2) as f32 * 3.0 + w;
                for s in 0..len as i32 {
                    let sf = s as f32;
                    let x = bx + (t * 1.8 + sf * 0.45 + k as f32).sin() * (0.4 + sf * 0.12);
                    let x2 = bx + (t * 1.8 + (sf + 1.0) * 0.45 + k as f32).sin() * (0.4 + (sf + 1.0) * 0.12);
                    let ch = slope_char(x2 - x, 2.0);
                    cv.puta(x.round() as i32, cy as i32 + 1 + s, ch, j.col, lit * 0.55 * (1.0 - sf / len));
                }
            }
        }
        // the light the jellyfish throw on the water around them
        for &(lx, ly, col, a) in &lights {
            for y in (ly - 6.0) as i32..(ly + 8.0) as i32 {
                for x in (lx - 14.0) as i32..(lx + 14.0) as i32 {
                    let d = ((x as f32 - lx) / 14.0).powi(2) + ((y as f32 - ly) / 6.0).powi(2);
                    if d < 1.0 {
                        cv.tint(x, y, col, a * 0.18 * (1.0 - d));
                    }
                }
            }
        }

        // the letters: plankton drifting in and lighting up
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let h = gh(g, 171);
            let at = tm.enter * (0.25 + 0.6 * h);
            let k = smooth(at, at + 1.6, t);
            if k <= 0.0 {
                continue;
            }
            let (ox, oy) = ((h * 37.0).sin() * 6.0 * (1.0 - k), (1.0 - k) * (4.0 + h * 6.0));
            // a near jellyfish brightens the letters it passes
            let mut near = 0.0f32;
            for &(lx, ly, _, a) in &lights {
                let d = ((g.x as f32 - lx) / 20.0).powi(2) + ((g.y as f32 - ly) / 8.0).powi(2);
                near = near.max((1.0 - d).max(0.0) * a);
            }
            // slow waves of glow rolling through
            let wave = 0.5 + 0.5 * (g.x as f32 * 0.05 - g.y as f32 * 0.1 - t * 1.1).sin();
            let fade = smooth(0.1 + h * 0.5, 0.35 + h * 0.5, out);
            let lum = (0.75 + 0.25 * wave + near * 0.4) * (1.0 - fade);
            let col = self.glow.lerp(f, 0.7 + 0.2 * k).lerp(Rgb(230, 255, 250), near * 0.3);
            let ch = if k < 0.6 { if h > 0.5 { '·' } else { '•' } } else { g.ch };
            let y = (g.y as f32 + oy + fade * 6.0).round() as i32;
            cv.tint(g.x, y, self.glow, 0.12 * lum * k);
            super::kit::put_as(cv, g, (g.x as f32 + ox).round() as i32, y, ch, col.scale(0.7 + 0.3 * lum), b, sc.a(i) * k * lum.min(1.0).max(0.35 * (1.0 - fade)));
        }
    }
}
