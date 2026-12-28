//! Disolver: the letters gather out of drifting particles; now and then a
//! letter breaks into dust and re-forms (on the clock: every digit that
//! changes with the minute); at the end everything bursts apart.

use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::font::Text;
use crate::util::*;

const DUST: &[char] = &['·', '.', ':', '*', '+', '\''];

/// A letter (or several) breaking into dust and the new one gathering.
pub struct Burst {
    pub t0: f32,
    outs: Vec<Part>,
    /// (start x, start y, glyph index in the new text, delay)
    ins: Vec<(f32, f32, usize, f32)>,
}

impl Burst {
    /// Break the glyphs of `slots` in `old`, gather those of `new`.
    pub fn new(sc: &Scene, old: &Text, new: &Text, slots: Vec<u16>, t0: f32, seed: u64) -> Burst {
        let mut rng = Rng::new(seed);
        let mut outs = Vec::new();
        for g in old.glyphs.iter().filter(|g| slots.contains(&g.slot)) {
            let (f, _) = sc.colors(g);
            let ang = rng.range(0.0, 6.283);
            let sp = rng.range(4.0, 22.0);
            outs.push(Part { x: g.x as f32, y: g.y as f32, vx: ang.cos() * sp, vy: ang.sin() * sp * 0.5 - 3.0, life: rng.range(0.6, 1.3), age: 0.0, ch: g.ch, col: f });
        }
        let ins = new
            .glyphs
            .iter()
            .enumerate()
            .filter(|(_, g)| slots.contains(&g.slot))
            .map(|(i, g)| {
                let ang = rng.range(0.0, 6.283);
                let r = rng.range(4.0, 16.0);
                (g.x as f32 + ang.cos() * r * 2.0, g.y as f32 + ang.sin() * r, i, rng.range(0.25, 0.7))
            })
            .collect();
        Burst { t0, outs, ins }
    }

    /// Per-glyph alpha for the new text while it gathers (1 when done).
    pub fn alpha(&self, t: f32, i: usize) -> Option<f32> {
        self.ins.iter().find(|p| p.2 == i).map(|p| smooth(p.3 + 0.55, p.3 + 0.8, t - self.t0))
    }

    pub fn done(&self, t: f32) -> bool {
        t - self.t0 > 2.0
    }

    pub fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        for p in &mut self.outs {
            p.step(dt, 6.0, 1.8);
        }
        for p in &self.outs {
            if !p.alive() {
                continue;
            }
            let k = p.fade();
            let ch = if p.age < 0.12 { p.ch } else { DUST[(p.x as usize + p.y as usize) % DUST.len()] };
            cv.puta(p.x as i32, p.y as i32, ch, p.col, k);
        }
        let lt = t - self.t0;
        for &(sx, sy, i, d) in &self.ins {
            let Some(g) = sc.text.glyphs.get(i) else { continue };
            let k = (lt - d) / 0.6;
            if !(0.0..1.0).contains(&k) {
                continue;
            }
            let e = ease_io(k);
            let (x, y) = (lerp(sx, g.x as f32, e), lerp(sy, g.y as f32, e));
            let (f, _) = sc.colors(g);
            cv.puta(x.round() as i32, y.round() as i32, DUST[i % DUST.len()], f.lerp(Rgb(255, 255, 255), 0.4 * (1.0 - e)), 0.4 + 0.6 * e);
        }
    }
}

struct Disolver {
    tm: Tm,
    starts: Vec<(f32, f32, f32)>,
    outs: Vec<(f32, f32, f32)>,
    bursts: Vec<Burst>,
    next: f32,
    rng: Rng,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x646973);
    let (cols, rows) = (sc.cols as f32, sc.rows as f32);
    let starts = sc
        .text
        .glyphs
        .iter()
        .map(|_| (rng.range(-0.1, 1.1) * cols, rng.range(-0.1, 1.1) * rows, rng.range(0.0, 0.5)))
        .collect();
    let (cx, cy) = (sc.text.cx(), sc.text.cy());
    let outs = sc
        .text
        .glyphs
        .iter()
        .map(|g| {
            let (dx, dy) = (g.x as f32 - cx, (g.y as f32 - cy) * 2.0);
            let d = (dx * dx + dy * dy).sqrt().max(1.0);
            let sp = rng.range(10.0, 45.0);
            (dx / d * sp + rng.range(-4.0, 4.0), dy / d * sp * 0.5 + rng.range(-3.0, 3.0), rng.range(0.0, 0.4))
        })
        .collect();
    Box::new(Disolver { tm, starts, outs, bursts: Vec::new(), next: tm.enter + 2.5, rng })
}

impl Effect for Disolver {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        // a drifting haze of dust, all scene long
        let haze = smooth(0.0, 2.0, t) * (1.0 - tm.p_out(t));
        for k in 0..(sc.cols * sc.rows / 120) {
            let (x0, y0) = (hf(k, 0, 1) * sc.cols as f32, hf(k, 1, 1) * sc.rows as f32);
            let x = (x0 + t * (2.0 + hf(k, 2, 1) * 4.0)) % sc.cols as f32;
            let y = y0 + (t * 0.5 + k as f32).sin() * 1.5;
            cv.puta(x as i32, y as i32, '·', sc.pal.dim, haze * 0.35 * hf(k, 3, 1));
        }

        // the logo only: now and then one letter breaks and comes back
        if !sc.clock && t > self.next && t < tm.hold - 2.5 {
            let slots = sc.text.glyphs.iter().map(|g| g.slot).max().unwrap_or(0) + 1;
            let s = self.rng.below(slots as usize) as u16;
            let seed = self.rng.u64();
            self.bursts.push(Burst::new(sc, &sc.text, &sc.text, vec![s], t, seed));
            self.next = t + self.rng.range(3.0, 5.0);
        }
        let out = t >= tm.hold;
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let mut a = sc.a(i);
            for bu in &self.bursts {
                if let Some(ba) = bu.alpha(t, i) {
                    a *= ba;
                }
            }
            if t < tm.enter {
                let Some(&(sx, sy, d)) = self.starts.get(i) else { continue };
                let k = (t / tm.enter - d * 0.6) / 0.55;
                if k <= 0.0 {
                    continue;
                }
                let e = ease_io(k);
                if k < 1.0 {
                    let (x, y) = (lerp(sx, g.x as f32, e), lerp(sy, g.y as f32, e) + (1.0 - e) * (t * 3.0 + i as f32).sin());
                    cv.puta(x.round() as i32, y.round() as i32, DUST[i % DUST.len()], f.lerp(sc.pal.text, 0.5 * (1.0 - e)), 0.3 + 0.7 * e);
                    continue;
                }
            } else if out {
                let Some(&(vx, vy, d)) = self.outs.get(i) else { continue };
                let k = (t - tm.hold - d * (tm.len - tm.hold) * 0.5).max(0.0);
                if k > 0.0 {
                    let drag = 1.0 - (-k * 1.2).exp();
                    let (x, y) = (g.x as f32 + vx * drag / 1.2, g.y as f32 + vy * drag / 1.2 + k * k * 1.5);
                    let ch = if k < 0.15 { g.ch } else { DUST[i % DUST.len()] };
                    cv.puta(x.round() as i32, y.round() as i32, ch, f, a * (1.0 - smooth(0.5, 2.5, k)));
                    continue;
                }
            }
            sc.put(cv, g, g.x, g.y, f, b, a);
        }
        for bu in &mut self.bursts {
            bu.draw(sc, t, dt, cv);
        }
        self.bursts.retain(|b| !b.done(t));
    }
}
