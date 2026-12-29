//! Galaxia: a spiral galaxy turns slowly behind the lettering. Stars leave
//! its arms and drift along curving paths into the letters; at the end the
//! letters come apart and their stars are pulled back into the arms.

use super::kit::gh;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Star {
    r: f32,
    a0: f32,
    b: f32,
    col: Rgb,
}

struct Galaxia {
    tm: Tm,
    stars: Vec<Star>,
    far: Vec<(i32, i32, f32)>,
    c: (f32, f32),
    rx: f32,
    tilt: f32,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x67616c61);
    let c = (sc.text.cx(), sc.text.cy());
    let rx = (sc.cols as f32 * 0.42).max(20.0);
    let arm_col = [sc.pal.cyan.lerp(Rgb(170, 200, 255), 0.5), sc.pal.magenta.lerp(Rgb(255, 170, 230), 0.4), sc.pal.main];
    let mut stars = Vec::new();
    let n = (sc.cols * sc.rows / 4).clamp(400, 6500);
    for k in 0..n {
        // two logarithmic arms with scatter, and a dense bulge
        let bulge = k % 5 == 0;
        let r = if bulge { rng.f().powi(2) * 0.25 } else { rng.f().powf(0.7) };
        let arm = (k % 2) as f32 * std::f32::consts::PI;
        let a0 = if bulge { rng.range(0.0, std::f32::consts::TAU) } else { arm + r * 7.0 + rng.range(-0.35, 0.35) * (1.0 - r * 0.5) };
        let col = if bulge || r < 0.2 { Rgb(255, 230, 190) } else { arm_col[rng.below(3)].lerp(Rgb(255, 255, 255), rng.f() * 0.4) };
        stars.push(Star { r, a0, b: rng.range(0.25, 1.0), col });
    }
    let far = (0..(sc.cols * sc.rows / 40).clamp(30, 800)).map(|_| (rng.below(sc.cols as usize) as i32, rng.below(sc.rows as usize) as i32, rng.f())).collect();
    Box::new(Galaxia { tm, stars, far, c, rx, tilt: rng.range(0.32, 0.42) })
}

impl Galaxia {
    /// Where a point of the disc at radius r (0..1) and angle a lands.
    fn place(&self, r: f32, a: f32) -> (f32, f32) {
        let (x, y) = (a.cos() * r * self.rx, a.sin() * r * self.rx * self.tilt);
        // a slight tilt of the disc
        let (s, c) = (0.25f32.sin(), 0.25f32.cos());
        (self.c.0 + x * c - y * s * 2.0, self.c.1 + (x * s * 0.5 + y * c))
    }
    fn spin(r: f32, t: f32) -> f32 {
        t * 0.09 / (0.25 + r).sqrt()
    }
}

impl Effect for Galaxia {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let vis = smooth(0.0, 3.0, t) * (1.0 - smooth(0.65, 1.0, out));
        super::kit::sky(sc, cv, Rgb(3, 3, 10), Rgb(6, 5, 16), vis * 0.85);
        for &(x, y, b) in &self.far {
            cv.puta(x, y, '.', sc.pal.dim.lerp(sc.pal.text, b), vis * b * 0.5 * (0.7 + 0.3 * (t * 2.0 + b * 40.0).sin()));
        }
        // the core's glow and the dust lane, on the background
        let core = Rgb(255, 210, 150).lerp(sc.pal.yellow, 0.3);
        for y in 0..sc.rows {
            for x in 0..sc.cols {
                let dx = (x as f32 - self.c.0) / (self.rx * 0.32);
                let dy = (y as f32 - self.c.1) / (self.rx * 0.32 * self.tilt);
                let d = dx * dx + dy * dy;
                if d < 9.0 {
                    cv.tint(x, y, core, vis * 0.5 * (-d * 1.1).exp());
                }
            }
        }
        for s in &self.stars {
            let a = s.a0 + Self::spin(s.r, t);
            let (x, y) = self.place(s.r, a);
            let tw = 0.75 + 0.25 * (t * 3.0 + s.a0 * 30.0).sin();
            let v = s.b * tw * vis;
            let ch = if v > 0.85 { '*' } else if v > 0.55 { '+' } else if v > 0.3 { '·' } else { '.' };
            cv.tint(x.round() as i32, y.round() as i32, s.col, v * 0.16 * (1.0 - s.r * 0.5));
            cv.puta(x.round() as i32, y.round() as i32, ch, s.col, (v * 1.25).min(1.0));
        }

        // the letters: every glyph cell is a star that leaves its orbit
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let h = gh(g, 21);
            let r0 = 0.25 + h * 0.75;
            let a0 = gh(g, 22) * std::f32::consts::TAU;
            let start = tm.enter * (0.15 + 0.45 * h);
            let fly = tm.enter * 0.35;
            let k_in = ((t - start) / fly).clamp(0.0, 1.0);
            let k_out = smooth(0.05 + h * 0.4, 0.45 + h * 0.4, out);
            let a = sc.a(i);
            let orbit = self.place(r0, a0 + Self::spin(r0, t));
            let here = (g.x as f32, g.y as f32);
            if k_in < 1.0 || k_out > 0.0 {
                let e = if k_in < 1.0 { ease_io(k_in) } else { 1.0 - ease_io(k_out) };
                if e <= 0.0 {
                    continue;
                }
                // a curving path: bend sideways along the way
                let (dx, dy) = (here.0 - orbit.0, here.1 - orbit.1);
                let bend = (e * std::f32::consts::PI).sin() * 0.25;
                let x = orbit.0 + dx * e - dy * bend * 2.0;
                let y = orbit.1 + dy * e + dx * bend * 0.25;
                let ch = if e > 0.92 { g.ch } else if e > 0.5 { '+' } else { '·' };
                cv.puta(x.round() as i32, y.round() as i32, ch, Rgb(255, 245, 230).lerp(f, e * 0.7), a * (0.4 + 0.6 * e));
                continue;
            }
            let since = t - start - fly;
            let shine = (-since * 2.0).exp();
            let tw = if hf(g.x, (t * 6.0) as i32 + g.y * 3, 23) > 0.992 { 0.5 } else { 0.0 };
            sc.put(cv, g, g.x, g.y, f.lerp(Rgb(255, 255, 255), (shine * 0.6 + tw).min(0.8)), b, a);
        }
    }
}
