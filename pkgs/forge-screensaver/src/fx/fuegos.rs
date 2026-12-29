//! Fuegos: rockets climb over a dark skyline and burst; the sparks of each
//! shell fall into place as part of the letters, which crackle and twinkle.
//! At the end the letters droop and fall like a willow firework.

use super::kit::gh;
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Shell {
    /// launch time, burst time
    t0: f32,
    tb: f32,
    x0: f32,
    bx: f32,
    by: f32,
    col: Rgb,
    /// does it make letters (or is it just a show in the sky)
    main: bool,
    done: bool,
}

struct Fuegos {
    tm: Tm,
    shells: Vec<Shell>,
    sparks: Vec<Part>,
    owner: Vec<usize>,
    rng: Rng,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x66756567);
    let pal = [sc.pal.main, sc.pal.second, sc.pal.magenta, sc.pal.cyan, sc.pal.yellow];
    let n = ((sc.text.width() as f32 / 26.0).round() as usize).clamp(3, 7);
    let mut shells = Vec::new();
    for k in 0..n {
        let bx = sc.text.x0 as f32 + (k as f32 + 0.5) / n as f32 * sc.text.width() as f32;
        let tb = tm.enter * (0.2 + 0.6 * k as f32 / n as f32) + rng.range(-0.2, 0.2);
        shells.push(Shell { t0: tb - 1.1, tb, x0: bx + rng.range(-8.0, 8.0), bx, by: sc.text.cy() - rng.range(2.0, 6.0), col: pal[k % pal.len()].saturate(1.3), main: true, done: false });
    }
    // more shells high in the sky through the hold
    let mut tt = tm.enter * 0.9;
    while tt < tm.hold {
        let bx = rng.range(0.08, 0.92) * sc.cols as f32;
        shells.push(Shell { t0: tt, tb: tt + rng.range(0.9, 1.3), x0: bx + rng.range(-6.0, 6.0), bx, by: rng.range(0.08, 0.3) * sc.rows as f32, col: rng.pick(&pal).saturate(1.3), main: false, done: false });
        tt += rng.range(0.5, 1.5);
    }
    // which shell makes each glyph: the nearest main burst
    let owner = sc
        .text
        .glyphs
        .iter()
        .map(|g| {
            (0..n)
                .min_by(|&a, &b| {
                    let d = |s: &Shell| (s.bx - g.x as f32).abs();
                    d(&shells[a]).partial_cmp(&d(&shells[b])).unwrap_or(std::cmp::Ordering::Equal)
                })
                .unwrap_or(0)
        })
        .collect();
    Box::new(Fuegos { tm, shells, sparks: Vec::new(), owner, rng })
}

impl Effect for Fuegos {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let night = smooth(0.0, 2.0, t) * (1.0 - smooth(0.7, 1.0, out));
        super::kit::sky(sc, cv, Rgb(4, 5, 14), Rgb(16, 14, 30), night * 0.8);
        // the skyline at the bottom
        let ground = sc.pal.bg.lerp(Rgb(2, 2, 6), 0.7);
        for x in 0..sc.cols {
            let h = 1 + (fbm(x as f32 * 0.07, 3.0, 71, 2) * 5.0) as i32 + if hf(x / 4, 0, 72) > 0.7 { 2 } else { 0 };
            for y in sc.rows - h..sc.rows {
                cv.tint(x, y, ground, night);
            }
        }
        // the whole sky warms with each burst
        let mut glow = 0.0f32;
        let mut glow_col = sc.pal.main;
        for s in &self.shells {
            let k = t - s.tb;
            if k > 0.0 && k < 1.5 {
                let v = (-k * 3.0).exp() * if s.main { 0.18 } else { 0.1 };
                if v > glow {
                    glow = v;
                    glow_col = s.col;
                }
            }
        }
        if glow > 0.01 {
            for y in 0..sc.rows {
                for x in 0..sc.cols {
                    cv.tint(x, y, glow_col, glow * night);
                }
            }
        }

        for si in 0..self.shells.len() {
            let s = &self.shells[si];
            // the rocket climbing, with a sparkling trail
            if t >= s.t0 && t < s.tb {
                let k = ease_out((t - s.t0) / (s.tb - s.t0));
                let x = lerp(s.x0, s.bx, k);
                let y = lerp(sc.rows as f32, s.by, k);
                cv.puta(x as i32, y as i32, '•', Rgb(255, 230, 190), night);
                for j in 1..6 {
                    let yy = y + j as f32 * 0.7;
                    cv.puta((x + (t * 30.0 + j as f32).sin() * 0.4) as i32, yy as i32, if j < 3 { '|' } else { '·' }, Rgb(255, 160, 80), night * (1.0 - j as f32 / 6.0));
                }
            }
            if t >= s.tb && !s.done {
                let (bx, by, col, main) = (s.bx, s.by, s.col, s.main);
                self.shells[si].done = true;
                let n = if main { 220 } else { 140 + self.rng.below(80) };
                let ring = self.rng.chance(0.35);
                for k in 0..n {
                    let ang = if ring { k as f32 / n as f32 * std::f32::consts::TAU } else { self.rng.range(0.0, std::f32::consts::TAU) };
                    let sp = if ring { 0.9 + self.rng.range(0.0, 0.1) } else { self.rng.f().sqrt() } * if main { 58.0 } else { 44.0 };
                    self.sparks.push(Part { x: bx, y: by, vx: ang.cos() * sp, vy: ang.sin() * sp * 0.5, life: self.rng.range(1.2, 2.3), age: 0.0, ch: '*', col });
                }
            }
        }
        for p in &mut self.sparks {
            p.step(dt, 9.0, 1.4);
        }
        self.sparks.retain(|p| p.alive());
        for p in &self.sparks {
            let k = p.fade();
            let twinkle = if k < 0.4 && hf(p.x as i32, (t * 20.0) as i32, 9) > 0.6 { 0.3 } else { 1.0 };
            let ch = if k > 0.7 { '*' } else if k > 0.4 { '+' } else { '·' };
            for j in 1..3 {
                let (tx, ty) = (p.x - p.vx * 0.03 * j as f32, p.y - p.vy * 0.03 * j as f32);
                cv.puta(tx as i32, ty as i32, '·', p.col, k * night * 0.45 / j as f32);
            }
            cv.puta(p.x as i32, p.y as i32, ch, p.col.lerp(Rgb(255, 255, 255), (k - 0.5).max(0.0) * 1.4), k.sqrt() * night * twinkle);
            cv.tint(p.x as i32, p.y as i32, p.col, k * 0.15 * night);
        }

        // the letters: each glyph is a spark from its shell that flies out
        // and stays where it belongs
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let o = self.owner.get(i).copied().unwrap_or(0).min(self.shells.len().saturating_sub(1));
            let Some(s) = self.shells.get(o) else { continue };
            let h = gh(g, 11);
            let dist = ((g.x as f32 - s.bx).powi(2) + ((g.y as f32 - s.by) * 2.0).powi(2)).sqrt();
            let fly = dist / 48.0 + h * 0.12;
            if t < s.tb + fly {
                continue;
            }
            let a = sc.a(i);
            let since = t - s.tb - fly;
            let hot = (-since * 1.5).exp();
            let col = s.col.lerp(Rgb(255, 255, 255), hot * 0.7).lerp(f, smooth(0.5, 3.0, since));
            // crackle in the hold
            let cr = if hf(g.x, (t * 12.0) as i32 + g.y, 13) > 0.985 { 0.6 } else { 0.0 };
            // the willow: they droop and fall, leaving trails
            let fall = smooth(h * 0.35, h * 0.35 + 0.5, out);
            if fall > 0.0 {
                let y = g.y as f32 + ease_in(fall) * (sc.rows as f32 - g.y as f32 + 4.0) * 0.8;
                let warm = heat(0.75 - fall * 0.4);
                let c = col.lerp(warm, smooth(0.0, 0.3, fall));
                let ch = if fall < 0.05 { g.ch } else if fall < 0.5 { '+' } else { '·' };
                let aa = a * (1.0 - smooth(0.55, 1.0, fall));
                cv.puta(g.x, y.round() as i32, ch, c, aa);
                for j in 1..4 {
                    cv.puta(g.x, (y - j as f32).round() as i32, '╎', c.scale(0.7), aa * 0.35 / j as f32);
                }
                continue;
            }
            sc.put(cv, g, g.x, g.y, col.lerp(Rgb(255, 255, 230), cr), b, a);
        }
    }
}
