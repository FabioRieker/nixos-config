//! Estanque: a koi pond seen from above. Water lilies float on the dark
//! water and koi glide beneath. Drops fall and their rings spread; where a
//! ring passes, the letters shine up on the surface. In the hold the fish
//! swim under the letters and a drop falls now and then. At the end one
//! great ring spreads from the middle and smooths them away.

use super::kit::gh;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Koi {
    cx: f32,
    cy: f32,
    rx: f32,
    ry: f32,
    w: f32,
    phase: f32,
    len: usize,
    col: Rgb,
    spot: Rgb,
}

struct Estanque {
    tm: Tm,
    koi: Vec<Koi>,
    pads: Vec<(f32, f32, f32, f32)>,
    drops: Vec<(f32, f32, f32)>,
    lit: Vec<f32>,
    rng: Rng,
    next: f32,
    water: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x6b6f6900);
    let (cols, rows) = (sc.cols as f32, sc.rows as f32);
    let koi = (0..rng.below(4) + 5)
        .map(|_| {
            let white = rng.chance(0.35);
            Koi {
                cx: rng.range(cols * 0.25, cols * 0.75),
                cy: rng.range(rows * 0.3, rows * 0.7),
                rx: rng.range(cols * 0.15, cols * 0.4),
                ry: rng.range(rows * 0.15, rows * 0.35),
                w: rng.range(0.12, 0.25) * if rng.chance(0.5) { 1.0 } else { -1.0 },
                phase: rng.range(0.0, 6.28),
                len: (rows * rng.range(0.25, 0.4)) as usize + 8,
                col: if white { Rgb(235, 232, 225) } else { Rgb(240, 120, 40).lerp(sc.pal.red, 0.2) },
                spot: if white { Rgb(230, 90, 40) } else { Rgb(245, 240, 230) },
            }
        })
        .collect();
    let mut pads = Vec::new();
    for _ in 0..60 {
        if pads.len() >= 9 {
            break;
        }
        let (x, y, r) = (rng.range(0.0, cols), rng.range(0.0, rows), rng.range(rows * 0.06, rows * 0.12).max(2.0));
        let near_text = x > sc.text.x0 as f32 - r * 2.0 && x < sc.text.x1 as f32 + r * 2.0 && y > sc.text.y0 as f32 - r && y < sc.text.y1 as f32 + r;
        if !near_text && pads.iter().all(|p: &(f32, f32, f32, f32)| ((p.0 - x) / 2.0).hypot(p.1 - y) > p.2 + r + 1.0) {
            pads.push((x, y, r, rng.range(0.0, 6.28)));
        }
    }
    let water = Rgb(16, 44, 46).lerp(sc.pal.bg, 0.25);
    Box::new(Estanque { tm, koi, pads, drops: Vec::new(), lit: vec![f32::MAX; (sc.cols * sc.rows).max(0) as usize], rng, next: 0.5, water })
}

const RING: f32 = 16.0;

impl Effect for Estanque {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let begin = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));
        // drops: many over the lettering at first, a few later
        while self.next < t && out <= 0.0 {
            let busy = t < tm.enter * 0.9;
            self.next += if busy { self.rng.range(0.15, 0.4) } else { self.rng.range(1.5, 3.5) };
            let (x, y) = if busy && self.rng.chance(0.8) {
                (self.rng.range(sc.text.x0 as f32, sc.text.x1 as f32), self.rng.range(sc.text.y0 as f32, sc.text.y1 as f32))
            } else {
                (self.rng.range(0.0, cols as f32), self.rng.range(0.0, rows as f32))
            };
            self.drops.push((x, y, t));
        }
        self.drops.retain(|d| t - d.2 < 4.0);
        let big = if out > 0.15 { Some((sc.text.cx(), sc.text.cy(), (out - 0.15) * (tm.len - tm.hold) * RING * 1.3)) } else { None };

        // the water: dark, with soft caustics, and the rings on it
        for y in 0..rows {
            for x in 0..cols {
                let c = noise(x as f32 * 0.08 + t * 0.15, y as f32 * 0.16 - t * 0.1, 501);
                let mut col = self.water.lerp(Rgb(40, 90, 90), c * 0.35);
                let mut ring = 0.0f32;
                for &(dx, dy, t0) in &self.drops {
                    let r = (t - t0) * RING;
                    let d = ((x as f32 - dx) / 2.0).hypot(y as f32 - dy);
                    let k = (1.0 - (d - r).abs() / 1.2).max(0.0) * (1.0 - (t - t0) / 4.0);
                    ring = ring.max(k);
                    if k > 0.5 && out <= 0.0 && sc.text.is_glyph(x, y) {
                        let c = &mut self.lit[(y * cols + x) as usize];
                        if *c == f32::MAX {
                            *c = t;
                        }
                    }
                }
                if let Some((bx, by, r)) = big {
                    let d = ((x as f32 - bx) / 2.0).hypot(y as f32 - by);
                    ring = ring.max((1.0 - (d - r * 0.5).abs() / 2.0).max(0.0) * (1.0 - out));
                }
                col = col.lerp(Rgb(170, 220, 215), ring * 0.3);
                cv.tint(x, y, col, begin);
                if ring > 0.35 {
                    cv.puta(x, y, if ring > 0.7 { '○' } else { '·' }, Rgb(190, 230, 225), ring * begin * 0.5);
                }
            }
        }

        // the koi, under the surface
        for k in &self.koi {
            let pos = |u: f32| (k.cx + (u * k.w + k.phase).cos() * k.rx, k.cy + (u * k.w * 1.7 + k.phase).sin() * k.ry);
            for s in (0..k.len).rev() {
                let u = t - s as f32 * 0.8 / (k.rx * k.w.abs()).max(1.0);
                let (x, y) = pos(u);
                let f = s as f32 / k.len as f32;
                let w = (if f < 0.2 { 0.7 + f * 1.5 } else { 1.0 - (f - 0.2) * 1.1 }).max(0.2) * (sc.rows as f32 * 0.04).max(1.2);
                let spot = noise(s as f32 * 0.6, k.phase * 3.0, 502) > 0.55;
                let col = if spot { k.spot } else { k.col };
                for yy in (y - w * 0.6).round() as i32..=(y + w * 0.6).round() as i32 {
                    for xx in (x - w).round() as i32..=(x + w).round() as i32 {
                        cv.tint(xx, yy, col.scale(0.85), begin * 0.8);
                    }
                }
                if s == k.len - 1 {
                    let (px, py) = pos(u - 0.2);
                    cv.puta(x.round() as i32, y.round() as i32, slope_char(x - px, (y - py) * 2.0), col, begin);
                }
            }
        }

        // the lily pads, with a notch and veins, and now and then a flower
        for &(px, py, r, rot) in &self.pads {
            for y in (py - r) as i32..=(py + r) as i32 {
                for x in (px - r * 2.0) as i32..=(px + r * 2.0) as i32 {
                    let (dx, dy) = ((x as f32 - px) / 2.0, y as f32 - py);
                    let d = dx.hypot(dy) / r;
                    let ang = dy.atan2(dx);
                    let notch = ((ang - rot + 3.14159).rem_euclid(6.28318) - 3.14159).abs() < 0.3;
                    if d > 1.0 || notch {
                        continue;
                    }
                    let col = Rgb(40, 110, 50).lerp(Rgb(90, 150, 60), (1.0 - d) * 0.5).lerp(sc.pal.green, 0.15);
                    cv.tint(x, y, col.scale(0.8), begin);
                    let vein = ((ang * 4.0).sin().abs() < 0.12) && d > 0.2;
                    cv.puta(x, y, if vein { '·' } else if d > 0.85 { '▒' } else { ' ' }, col.lerp(Rgb(200, 230, 150), 0.3), begin * 0.7);
                }
            }
        }

        // the letters, shining on the surface once a ring has reached them
        let finish = smooth(tm.enter * 0.85, tm.enter, t);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let idx = (g.y.clamp(0, rows - 1) * cols + g.x.clamp(0, cols - 1)) as usize;
            let since = t - self.lit[idx];
            let k = if since >= 0.0 { smooth(0.0, 0.6, since) } else { 0.0 }.max(finish);
            if k <= 0.0 {
                continue;
            }
            let mut gone = 0.0;
            if let Some((bx, by, r)) = big {
                let d = ((g.x as f32 - bx) / 2.0).hypot(g.y as f32 - by);
                gone = smooth(d - 2.0, d + 6.0 + gh(g, 503) * 6.0, r * 0.5);
            }
            let shim = noise(g.x as f32 * 0.3, g.y as f32 * 0.6 + t * 0.8, 504);
            let col = f.lerp(Rgb(230, 250, 245), (shim - 0.6).max(0.0) * 0.8 + (-since.max(0.0) * 2.0).exp() * 0.4 * (since >= 0.0) as i32 as f32);
            let x = g.x + if gone > 0.1 { ((g.y as f32 * 0.8 + t * 6.0).sin() * gone * 3.0).round() as i32 } else { 0 };
            sc.put(cv, g, x, g.y, col, b, sc.a(i) * k * (1.0 - gone) * begin);
        }
    }
}
