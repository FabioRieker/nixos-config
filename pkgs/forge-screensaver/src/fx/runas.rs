//! Runas: a magic circle draws itself on the ground around the lettering:
//! the outer ring, a band of runes written one by one, an inner ring
//! turning the other way and a star joining its points. Then the letters
//! kindle at its centre and a column of light rises. At the end the
//! circle unwinds and the runes go out.

use super::kit::{arc, ell, gh};
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;
use std::f32::consts::{PI, TAU};

const RUNE: &[char] = &['Ж', 'Ψ', 'Φ', 'Ω', 'Δ', 'Ξ', 'Λ', 'Σ', 'Ђ', 'Џ', 'Ћ', 'Ъ', 'Љ', 'Њ', 'Ѓ', 'Ї', 'ψ', 'λ', '¥', '‡', '†', '∆', '≡', 'ж'];

struct Runas {
    tm: Tm,
    c: (f32, f32),
    r: (f32, f32),
    runes: Vec<char>,
    motes: Vec<Part>,
    rng: Rng,
    arcane: Rgb,
    gold: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x72756e61);
    let c = (sc.text.cx(), sc.text.cy());
    let rx = (sc.text.width() as f32 * 0.62 + 6.0).min(sc.cols as f32 * 0.49);
    let ry = (rx * 0.42).min(sc.rows as f32 * 0.47).max(sc.text.height() as f32 * 0.75);
    let n = ((rx * 0.55) as usize).clamp(12, 120);
    let runes = (0..n).map(|_| rng.pick(RUNE)).collect();
    Box::new(Runas { tm, c, r: (rx, ry), runes, motes: Vec::new(), rng, arcane: sc.pal.cyan.lerp(sc.pal.main, 0.4).saturate(1.3), gold: sc.pal.yellow.lerp(Rgb(255, 210, 140), 0.5) })
}

impl Effect for Runas {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let e = tm.enter;
        let (c, r) = (self.c, self.r);
        let dark = smooth(0.0, 1.5, t) * (1.0 - smooth(0.8, 1.0, out));
        super::kit::sky(sc, cv, Rgb(6, 6, 14), Rgb(10, 8, 20), dark * 0.6);
        // unwinding at the end: every part shrinks its sweep back
        let unwind = 1.0 - smooth(0.0, 0.7, out);
        let pulse = 0.85 + 0.15 * (t * 2.2).sin();
        let col = self.arcane;
        let ring = |k: f32| -> f32 { smooth(0.0, 1.0, k).min(unwind) * TAU };
        // the glow on the ground inside the circle
        let fill = smooth(e * 0.75, e, t) * unwind;
        if fill > 0.01 {
            for y in (c.1 - r.1) as i32..=(c.1 + r.1) as i32 {
                for x in (c.0 - r.0) as i32..=(c.0 + r.0) as i32 {
                    let d = ((x as f32 - c.0) / r.0).powi(2) + ((y as f32 - c.1) / r.1).powi(2);
                    if d < 1.0 {
                        cv.tint(x, y, col, fill * 0.16 * (1.0 - d) * pulse);
                    }
                }
            }
        }
        // the outer double ring
        let rot = t * 0.05;
        let s1 = ring((t - e * 0.05) / (e * 0.22));
        arc(cv, c, r, -PI / 2.0, s1, None, col, dark * 0.95);
        arc(cv, c, (r.0 - 2.0, r.1 - 1.0), -PI / 2.0, s1, Some('·'), col, dark * 0.6);
        // the band of runes, written one after the other, turning slowly
        let n = self.runes.len();
        let (rr0, rr1) = ((r.0 - 4.5, r.1 - 2.2), (r.0 - 7.0, r.1 - 3.4));
        for (k, &ch) in self.runes.iter().enumerate() {
            let f = k as f32 / n as f32;
            let at = e * (0.2 + 0.3 * f);
            let shown = smooth(at, at + 0.25, t) * smooth(f - 0.05, f, unwind + 0.0001);
            if shown <= 0.0 {
                continue;
            }
            let ang = -PI / 2.0 + f * TAU + rot;
            let (x, y) = ell(c.0, c.1, (rr0.0 + rr1.0) / 2.0, (rr0.1 + rr1.1) / 2.0, ang);
            // a wave of light runs round the band in the hold
            let wave = (1.0 - ((f - (t * 0.15).fract()).abs() * 8.0)).max(0.0);
            let flash = (-(t - at - 0.25).max(0.0) * 4.0).exp();
            cv.puta(x.round() as i32, y.round() as i32, ch, col.lerp(self.gold, wave.max(flash) * 0.8), dark * shown * (0.7 + 0.3 * wave.max(flash)));
        }
        let s2 = ring((t - e * 0.45) / (e * 0.15));
        arc(cv, c, rr1, PI / 2.0, -s2, None, col, dark * 0.75);
        // the inner ring turning the other way, with small marks
        let ri = (r.0 * 0.62, r.1 * 0.62);
        let s3 = ring((t - e * 0.5) / (e * 0.15));
        arc(cv, c, ri, PI / 2.0, s3, None, col, dark * 0.8);
        let marks = 24;
        for k in 0..marks {
            let ang = k as f32 / marks as f32 * TAU - rot * 2.0;
            if (k as f32 / marks as f32) * TAU > s3 {
                continue;
            }
            let (x, y) = ell(c.0, c.1, ri.0 + 1.5, ri.1 + 0.7, ang);
            cv.puta(x.round() as i32, y.round() as i32, if k % 3 == 0 { '◆' } else { '·' }, self.gold, dark * 0.8);
        }
        // the star: seven points joined two apart, drawn line by line
        let pts = 7;
        let sk = smooth(e * 0.6, e * 0.85, t).min(unwind);
        for k in 0..pts {
            let lf = ((sk * pts as f32) - k as f32).clamp(0.0, 1.0);
            if lf <= 0.0 {
                continue;
            }
            let a0 = -PI / 2.0 + k as f32 / pts as f32 * TAU + rot;
            let a1 = a0 + 3.0 / pts as f32 * TAU;
            let p0 = ell(c.0, c.1, ri.0, ri.1, a0);
            let p1 = ell(c.0, c.1, ri.0, ri.1, a1);
            let text = &sc.text;
            cv.line(p0, p1, lf, col.lerp(self.gold, 0.3), dark * 0.55 * pulse, &|x, y| !text.is_glyph(x, y));
        }

        // the column of light when the letters kindle
        let kindle = e * 0.86;
        let col_k = smooth(kindle, kindle + 0.3, t) * (1.0 - smooth(kindle + 0.5, kindle + 2.5, t));
        if col_k > 0.01 {
            for y in 0..sc.rows {
                for x in (c.0 - r.0 * 0.6) as i32..(c.0 + r.0 * 0.6) as i32 {
                    let d = ((x as f32 - c.0) / (r.0 * 0.6)).abs();
                    let up = if (y as f32) < c.1 { 1.0 } else { 0.5 };
                    cv.tint(x, y, self.gold, col_k * 0.35 * (1.0 - d).powi(2) * up);
                }
            }
        }
        // the letters: from the centre outward
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let d = (((g.x as f32 - c.0) / r.0).powi(2) + ((g.y as f32 - c.1) / r.1).powi(2)).sqrt();
            let at = kindle + d * 0.8;
            let k = smooth(at, at + 0.3, t);
            let gone = smooth(0.25 + (1.0 - d) * 0.4, 0.45 + (1.0 - d) * 0.4, out);
            if k <= 0.0 || gone >= 1.0 {
                continue;
            }
            let flash = (-(t - at).max(0.0) * 2.5).exp();
            let shimmer = 0.15 * (t * 3.0 + g.x as f32 * 0.2 - g.y as f32 * 0.5).sin().max(0.0);
            let colr = f.lerp(self.gold, flash * 0.7).lerp(col, shimmer);
            sc.put(cv, g, g.x, g.y, colr, b, sc.a(i) * k * (1.0 - gone));
            // motes rising from the letters in the hold
            if t > kindle && out == 0.0 && gh(g, 151) > 0.5 && self.rng.chance(dt * 0.05) {
                self.motes.push(Part { x: g.x as f32, y: g.y as f32, vx: self.rng.range(-0.5, 0.5), vy: self.rng.range(-4.0, -1.5), life: self.rng.range(1.0, 2.5), age: 0.0, ch: '·', col: self.gold });
            }
        }
        for p in &mut self.motes {
            p.step(dt, 0.0, 0.2);
        }
        self.motes.retain(|p| p.alive());
        for p in &self.motes {
            let k = p.fade();
            let (x, y) = (p.x as i32, p.y as i32);
            if sc.text.is_glyph(x, y) {
                // over a letter a mote is only a glint
                cv.tint(x, y, p.col, k * 0.4 * dark);
            } else {
                cv.puta(x, y, if k > 0.7 { '+' } else { '·' }, p.col, k * 0.8 * dark);
            }
        }
    }
}
