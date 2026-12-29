//! Dragón: a long eastern dragon swims in out of the dark, its scaled body
//! rippling, and coils round the lettering, passing behind it and in
//! front of it. Wherever its body brushes the letters they catch a golden
//! fire. In the hold it circles, breathing sparks; at the end it uncoils
//! and flies off, and the letters burn down to embers.

use super::kit::gh;
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const SEGS: usize = 240;
const GAP: f32 = 0.015;

struct Dragon {
    tm: Tm,
    lit: Vec<f32>,
    sparks: Vec<Part>,
    rng: Rng,
    body: Rgb,
    belly: Rgb,
    fire: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let body = sc.pal.red.lerp(Rgb(190, 40, 40), 0.4);
    let belly = Rgb(250, 200, 110).lerp(sc.pal.yellow, 0.3);
    let fire = Rgb(255, 180, 70).lerp(sc.pal.main, 0.25);
    Box::new(Dragon { tm, lit: vec![f32::MAX; (sc.cols * sc.rows).max(0) as usize], sparks: Vec::new(), rng: Rng::new(sc.seed ^ 0x64726167), body, belly, fire })
}

impl Dragon {
    /// Where the head was at time u: a loop round the lettering that
    /// tightens from far away during the entrance and widens off screen
    /// at the end. Returns (x, y, depth) with depth > 0 in front.
    fn at(&self, sc: &Scene, u: f32) -> (f32, f32, f32) {
        let tm = self.tm;
        let (cx, cy) = (sc.text.cx(), sc.text.cy());
        let rx = (sc.text.x1 - sc.text.x0) as f32 * 0.5 + 10.0;
        let ry = ((sc.text.y1 - sc.text.y0) as f32 * 0.5 + 5.0).min(sc.rows as f32 * 0.45);
        let far = 1.0 + 1.8 * (1.0 - smooth(0.0, tm.enter * 0.75, u)) + 2.2 * smooth(tm.hold + 0.5, tm.len - 0.5, u).powi(2);
        let ang = u * 0.9 + 2.6;
        let wig = (u * 3.1).sin() * 1.5;
        let x = cx + ang.cos() * rx * far + ang.sin() * wig * 2.0;
        let y = cy + ang.sin() * ry * far.powf(0.6) - ang.cos() * wig + (u * 1.7).sin() * 1.5;
        (x, y, ang.sin())
    }
}

impl Effect for Dragon {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let night = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));
        super::kit::sky(sc, cv, Rgb(10, 6, 14), Rgb(30, 14, 18).lerp(sc.pal.bg, 0.3), night);
        // drifting cloud wisps
        for y in 0..rows {
            for x in 0..cols {
                let n = fbm(x as f32 * 0.03 + t * 0.05, y as f32 * 0.09, 481, 3);
                if n > 0.55 {
                    cv.tint(x, y, Rgb(70, 50, 60), (n - 0.55) * 0.8 * night);
                }
            }
        }

        let pts: Vec<(f32, f32, f32)> = (0..SEGS).map(|k| self.at(sc, t - k as f32 * GAP)).collect();
        let girth = (rows as f32 * 0.04).max(1.6);
        let width = |k: usize| {
            let f = k as f32 / SEGS as f32;
            (if f < 0.06 { 1.0 } else { 1.05 - f * 0.9 }).max(0.2) * girth
        };
        // the body passes over the letters behind and in front: either
        // way it sets them alight
        if out <= 0.0 {
            for (k, &(x, y, _)) in pts.iter().enumerate().step_by(2) {
                let w = width(k);
                for yy in (y - w) as i32..=(y + w) as i32 {
                    for xx in (x - w * 2.0) as i32..=(x + w * 2.0) as i32 {
                        if xx >= 0 && yy >= 0 && xx < cols && yy < rows && sc.text.is_glyph(xx, yy) {
                            let c = &mut self.lit[(yy * cols + xx) as usize];
                            if *c == f32::MAX {
                                *c = t;
                            }
                        }
                    }
                }
            }
        }
        let draw_body = |cv: &mut Canvas, front: bool| {
            for k in (0..SEGS).rev() {
                let (x, y, depth) = pts[k];
                if (depth > 0.0) != front {
                    continue;
                }
                let w = width(k);
                let shade = 0.55 + 0.45 * depth.max(-0.4);
                for yy in (y - w).round() as i32..=(y + w).round() as i32 {
                    for xx in (x - w * 2.0).round() as i32..=(x + w * 2.0).round() as i32 {
                        let (dx, dy) = ((xx as f32 - x) / (w * 2.0), (yy as f32 - y) / w);
                        let d = (dx * dx + dy * dy).sqrt();
                        if d > 1.0 {
                            continue;
                        }
                        // belly underneath, scales on top, a dark rim
                        let under = dy > 0.35;
                        let col = if under { self.belly.scale(0.8) } else { self.body.lerp(Rgb(255, 120, 80), (1.0 - d) * 0.3) };
                        let col = col.scale(shade * if d > 0.8 { 0.6 } else { 1.0 });
                        cv.tint(xx, yy, col, night);
                        let ch = if under { if (k / 4) % 2 == 0 { '═' } else { '─' } } else if (xx + k as i32) % 3 == 0 { '◆' } else { '▓' };
                        cv.puta(xx, yy, ch, col.lerp(Rgb(255, 220, 160), 0.2), night * 0.7);
                    }
                }
                // the spines along the back
                if k % 8 == 0 && k > 12 {
                    cv.puta(x.round() as i32, (y - w).round() as i32 - 1, '^', self.fire.scale(shade), night);
                }
            }
        };
        draw_body(cv, false);

        // the letters, burning gold where the dragon has touched them
        let finish = smooth(tm.enter * 0.85, tm.enter, t);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let idx = (g.y.clamp(0, rows - 1) * cols + g.x.clamp(0, cols - 1)) as usize;
            let since = t - self.lit[idx];
            let k = if since >= 0.0 { smooth(0.0, 0.5, since) } else { 0.0 }.max(finish);
            if k <= 0.0 {
                continue;
            }
            let h = gh(g, 482);
            let burn = smooth(0.35 + h * 0.3, 0.6 + h * 0.35, out);
            let flame = (-since.max(0.0) * 1.2).exp() * (since >= 0.0) as i32 as f32;
            let flicker = noise(g.x as f32 * 0.3, g.y as f32 * 0.5 - t * 3.0, 483);
            let col = f.lerp(self.fire, flame * 0.7 + flicker * 0.15).lerp(Rgb(90, 30, 20), burn);
            let a = sc.a(i) * k * (1.0 - smooth(0.6, 1.0, burn)) * night;
            if burn > 0.4 {
                super::kit::put_as(cv, g, g.x, g.y, if flicker > 0.5 { '∙' } else { '·' }, self.fire, b.map(|b| b.scale(1.0 - burn)), a);
            } else {
                sc.put(cv, g, g.x, g.y, col, b, a);
            }
        }

        draw_body(cv, true);
        // the head: a bigger snout, an eye, horns and long whiskers
        let (hx, hy, depth) = pts[0];
        let (nx, ny, _) = pts[3];
        let (dx, dy) = (hx - nx, hy - ny);
        let dl = (dx * dx + dy * dy).sqrt().max(1e-3);
        let (dx, dy) = (dx / dl, dy / dl);
        let shade = 0.55 + 0.45 * depth.max(-0.4);
        for k in 0..3 {
            let (x, y) = (hx + dx * k as f32 * 1.5, hy + dy * k as f32 * 0.8);
            let w = (1.15 - k as f32 * 0.25) * girth;
            for yy in (y - w).round() as i32..=(y + w).round() as i32 {
                for xx in (x - w * 2.0).round() as i32..=(x + w * 2.0).round() as i32 {
                    let d = (((xx as f32 - x) / (w * 2.0)).powi(2) + ((yy as f32 - y) / w).powi(2)).sqrt();
                    if d <= 1.0 {
                        cv.tint(xx, yy, self.body.lerp(Rgb(255, 140, 90), 0.2).scale(shade), night);
                        cv.puta(xx, yy, '▓', self.body.lerp(Rgb(255, 200, 150), 0.3).scale(shade), night * 0.6);
                    }
                }
            }
        }
        cv.puta((hx + dx * 1.0 - dy * 2.0).round() as i32, (hy - 1.0).round() as i32, '●', Rgb(255, 240, 160), night);
        for side in [-1.0f32, 1.0] {
            // horns sweep back, whiskers trail and wave
            for s in 1..5 {
                let (x, y) = (hx - dx * s as f32 * 1.4 + side * dy * 0.5, hy - 2.0 - s as f32 * 0.5);
                cv.puta(x.round() as i32, y.round() as i32, slope_char(-dx, -0.5), self.belly, night * 0.9);
            }
            for s in 0..16 {
                let f = s as f32;
                let wave = (t * 3.0 + f * 0.5 + side).sin() * f * 0.12;
                let (x, y) = (hx + dx * 4.0 - dx * f * 1.2 + side * 0.3, hy + side * 1.0 + dy * 0.5 + wave + side * f * 0.15);
                cv.puta(x.round() as i32, y.round() as i32, '~', self.belly.lerp(self.fire, 0.4), night * (1.0 - f / 16.0));
            }
        }
        // sparks breathed out in the hold
        if t > tm.enter && out < 0.3 && (t * 0.6).fract() < 0.25 {
            for _ in 0..(dt * 200.0) as usize {
                let sp = self.rng.range(10.0, 26.0);
                let spread = self.rng.range(-0.35, 0.35);
                self.sparks.push(Part { x: hx + dx * 4.0, y: hy + dy * 2.0, vx: (dx - dy * spread) * sp, vy: (dy + dx * spread) * sp * 0.5, life: self.rng.range(0.4, 1.0), age: 0.0, ch: '∙', col: self.fire });
            }
        }
        for p in &mut self.sparks {
            p.step(dt, -4.0, 1.5);
        }
        self.sparks.retain(|p| p.alive());
        for p in &self.sparks {
            let k = p.fade();
            let c = Rgb(255, 250, 220).lerp(self.fire, 1.0 - k).lerp(Rgb(180, 40, 20), (1.0 - k).powi(2));
            cv.tint(p.x.round() as i32, p.y.round() as i32, c, k * 0.3 * night);
            cv.puta(p.x.round() as i32, p.y.round() as i32, if k > 0.6 { '*' } else { '·' }, c, k * night);
        }
    }
}
