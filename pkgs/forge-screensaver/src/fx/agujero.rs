//! Agujero negro: a field of stars bent around a black hole with a glowing
//! accretion disk; the letters fall in on spiralling orbits and settle in
//! front of it, and at the end they spiral down into it.

use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::font::Text;
use crate::util::*;

struct Star {
    r: f32,
    a: f32,
    b: f32,
    tw: f32,
}

struct Orbit {
    r0: f32,
    a0: f32,
    delay: f32,
    dur: f32,
    spin: f32,
}

struct Agujero {
    tm: Tm,
    stars: Vec<Star>,
    orbits: Vec<Orbit>,
    c: (f32, f32),
    rh: f32,
    text: Text,
    version: u32,
}

/// The letters sit below the black hole.
fn area(sc: &Scene) -> (f32, f32, f32, f32) {
    let (c, r) = (sc.cols as f32, sc.rows as f32);
    (c / 2.0, r * 0.8, c * 0.5, r * 0.2)
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x626c6b);
    let c = (sc.cols as f32 / 2.0, sc.rows as f32 * 0.36);
    // event horizon radius in rows
    let rh = (sc.rows as f32 * 0.14).max(2.0);
    let text = (sc.relayout)(area(sc));
    let maxr = ((sc.cols as f32 / 2.0).powi(2) / 4.0 + (sc.rows as f32 / 2.0).powi(2)).sqrt() * 1.1;
    let stars = (0..(sc.cols * sc.rows / 22).clamp(80, 1500))
        .map(|_| Star { r: rng.range(0.0, 1.0).sqrt() * maxr, a: rng.range(0.0, 6.283), b: rng.range(0.2, 1.0), tw: rng.range(0.0, 6.283) })
        .collect();
    let orbits = text
        .glyphs
        .iter()
        .map(|g| {
            let (dx, dy) = ((g.x as f32 - c.0) * 0.5, g.y as f32 - c.1);
            Orbit {
                r0: rng.range(1.6, 2.6) * (dx * dx + dy * dy).sqrt().max(rh * 2.0),
                a0: rng.range(0.0, 6.283),
                delay: tm.enter * rng.range(0.15, 0.5),
                dur: tm.enter * rng.range(0.4, 0.5),
                spin: rng.range(1.0, 2.2),
            }
        })
        .collect();
    Box::new(Agujero { tm, stars, orbits, c, rh, text, version: sc.version })
}

impl Effect for Agujero {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        if sc.version != self.version {
            self.text = (sc.relayout)(area(sc));
            self.version = sc.version;
        }
        let out = tm.p_out(t);
        let (cx, cy, rh) = (self.c.0, self.c.1, self.rh);
        let sky = smooth(0.0, 2.0, t) * (1.0 - smooth(0.6, 1.0, out));
        let disk_a = smooth(0.5, tm.enter * 0.5, t) * (1.0 - smooth(0.45, 0.85, out));

        // stars, lensed: seen further out than they are (Einstein ring)
        let re = rh * 1.6;
        for s in &self.stars {
            let a = s.a + t * 0.02 / (1.0 + s.r * 0.05);
            let r = (s.r + (s.r * s.r + 4.0 * re * re).sqrt()) / 2.0;
            let (x, y) = (cx + a.cos() * r * 2.0, cy + a.sin() * r);
            let v = s.b * (0.65 + 0.35 * (t * 1.7 + s.tw).sin());
            let ch = if v > 0.85 { '+' } else if v > 0.55 { '·' } else { '.' };
            // stars pile up into a bright ring near the edge of the shadow
            let near = smooth(re * 1.6, re, r);
            let col = sc.pal.text.lerp(sc.pal.blue, 0.4 - near * 0.3);
            cv.puta(x as i32, y as i32, ch, col, sky * v * (0.6 + 0.4 * near));
        }

        // the disk, tilted, turning; hot inside, brighter on the side
        // coming toward us
        let (r_in, r_out) = (rh * 1.5, rh * 3.6);
        let tilt = 0.22;
        let hot = Rgb(255, 236, 200);
        let warm = sc.pal.main.lerp(Rgb(255, 140, 50), 0.6);
        let y_span = (r_out * 1.05) as i32;
        let x_span = (r_out * 2.0 * 1.05) as i32;
        if disk_a > 0.01 {
            for y in (cy as i32 - y_span - 2).max(0)..(cy as i32 + y_span + 2).min(sc.rows) {
                for x in (cx as i32 - x_span).max(0)..(cx as i32 + x_span).min(sc.cols) {
                    let (dx, dy) = ((x as f32 + 0.5 - cx) * 0.5, y as f32 + 0.5 - cy);
                    let hole = (dx * dx + dy * dy).sqrt();
                    // the far side of the disk is bent up over the hole
                    let front = dy >= 0.0;
                    let dyd = if front { dy / tilt } else { dy / tilt };
                    let rd = (dx * dx + dyd * dyd).sqrt();
                    let mut v = 0.0;
                    if rd > r_in && rd < r_out {
                        let ang = dyd.atan2(dx);
                        let u = (rd - r_in) / (r_out - r_in);
                        let streak = fbm(ang * 3.0 - t * (1.2 / (0.4 + u)), u * 6.0, 31, 3);
                        let doppler = 1.0 + 0.55 * ang.cos();
                        v = (1.0 - u).powf(1.4) * (0.35 + 0.9 * streak) * doppler;
                    }
                    // lensed image of the far side: an arc above the shadow
                    let arc = (hole - rh * 1.25).abs();
                    if !front && arc < rh * 0.45 {
                        let ang = dy.atan2(dx);
                        let s = fbm(ang * 4.0 + t * 0.9, 2.0, 33, 2);
                        v = v.max((1.0 - arc / (rh * 0.45)) * (0.4 + 0.5 * s) * 0.8);
                    }
                    if hole < rh && !(front && v > 0.0) {
                        // the shadow itself: pure black
                        cv.put2(x, y, ' ', Rgb(0, 0, 0), sc.pal.bg.lerp(Rgb(0, 0, 0), disk_a));
                        continue;
                    }
                    // photon ring
                    let ring = (1.0 - ((hole - rh) / 0.6).abs()).max(0.0);
                    v = v.max(ring * 0.9);
                    if v <= 0.03 {
                        continue;
                    }
                    let v = (v * disk_a).min(1.2);
                    let col = warm.lerp(hot, (v - 0.4).max(0.0) * 1.3);
                    let ch = match (v * 9.0) as i32 {
                        0 => '.',
                        1 => '·',
                        2 => ':',
                        3 => '-',
                        4 => '=',
                        5 => '+',
                        6 => '*',
                        7 => '#',
                        _ => '@',
                    };
                    cv.tint(x, y, warm, v * 0.3);
                    cv.puta(x, y, ch, col, v.min(1.0));
                }
            }
        }

        // the letters on their orbits
        for (i, g) in self.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let (tx, ty) = ((g.x as f32 - cx) * 0.5, g.y as f32 - cy);
            let (tr, ta) = ((tx * tx + ty * ty).sqrt(), ty.atan2(tx));
            let o = match self.orbits.get(i) {
                Some(o) if t < tm.hold || out > 0.0 => o,
                _ => {
                    sc.put(cv, g, g.x, g.y, f, b, 1.0);
                    continue;
                }
            };
            let (r, a, col, alpha) = if t < tm.hold {
                let k = (t - o.delay) / o.dur;
                if k <= 0.0 {
                    continue;
                }
                let e = ease_out(k);
                let turns = (1.0 - e) * o.spin * 6.283;
                (lerp(o.r0, tr, e), ta + turns + (o.a0 - ta) * (1.0 - e) * 0.0, f.lerp(hot, 1.0 - e), smooth(0.0, 0.3, k))
            } else {
                // falling in: radius shrinks, it turns faster, reddens
                let k = ((out - hf(g.x, g.y, 2) * 0.25) / 0.6).clamp(0.0, 1.0);
                let e = ease_in(k);
                let r = lerp(tr, 0.0, e);
                let a = ta + e * (3.0 + o.spin * 2.0);
                (r, a, f.lerp(Rgb(200, 40, 20), e), 1.0 - smooth(0.7, 1.0, k))
            };
            let (x, y) = (cx + a.cos() * r * 2.0, cy + a.sin() * r * if t < tm.hold { 1.0 } else { 1.0 });
            let ch = if (r - tr).abs() > 1.0 { if r < rh * 1.2 { '·' } else { '*' } } else { g.ch };
            let a = alpha * if t >= tm.hold && r < rh * 0.8 { 0.0 } else { 1.0 };
            if ch == g.ch {
                sc.put(cv, g, x.round() as i32, y.round() as i32, col, b, a);
            } else {
                cv.puta(x.round() as i32, y.round() as i32, ch, col, a);
            }
        }
    }
}
