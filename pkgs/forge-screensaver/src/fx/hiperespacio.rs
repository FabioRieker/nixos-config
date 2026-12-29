//! Hiperespacio: a quiet star field starts to move, the stars stretch into
//! streaks and the jump begins; at the drop-out a flash, and the letters
//! are there, rushing in from the distance and settling. In the hold the
//! stars drift slowly past. At the end the jump starts again and the
//! letters are pulled into streaks with the stars.

use super::kit::gh;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Star {
    x: f32,
    y: f32,
    z: f32,
    col: Rgb,
}

struct Hiper {
    tm: Tm,
    stars: Vec<Star>,
    rng: Rng,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x68797065);
    let tints = [Rgb(255, 255, 255), Rgb(190, 215, 255), sc.pal.blue.lerp(Rgb(255, 255, 255), 0.5), sc.pal.cyan.lerp(Rgb(255, 255, 255), 0.4), sc.pal.main.lerp(Rgb(255, 255, 255), 0.5)];
    let n = (sc.cols * sc.rows / 22).clamp(150, 1400);
    let stars = (0..n).map(|_| Star { x: rng.range(-1.0, 1.0), y: rng.range(-1.0, 1.0), z: rng.range(0.05, 1.0), col: rng.pick(&tints) }).collect();
    Box::new(Hiper { tm, stars, rng })
}

impl Hiper {
    /// The ship's speed (depth units per second).
    fn speed(&self, t: f32) -> f32 {
        let tm = self.tm;
        let arrive = tm.enter * 0.8;
        let go = smooth(tm.enter * 0.12, arrive - 0.6, t);
        let stop = smooth(arrive - 0.25, arrive + 0.2, t);
        let again = smooth(0.1, 0.55, tm.p_out(t));
        0.06 + 2.6 * go * go * (1.0 - stop) + 3.2 * again * again
    }
}

impl Effect for Hiper {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols as f32, sc.rows as f32);
        let (cx, cy) = (sc.text.cx() + 0.5, sc.text.cy() + 0.5);
        let fx = cols.max(rows * 2.0) * 0.5;
        let fy = fx * 0.5;
        let v = self.speed(t);
        let arrive = tm.enter * 0.8;
        let warp = ((v - 0.06) / 2.6).clamp(0.0, 1.0);
        let fade_in = smooth(0.0, 1.5, t) * (1.0 - smooth(0.85, 1.0, out));

        // the tunnel: a blue haze round the vanishing point while jumping
        if warp > 0.05 {
            for y in 0..sc.rows {
                for x in 0..sc.cols {
                    let (dx, dy) = ((x as f32 - cx) / fx, (y as f32 - cy) / fy);
                    let r = (dx * dx + dy * dy).sqrt();
                    let ang = dy.atan2(dx);
                    let swirl = noise(ang * 3.0 + t * 0.6, r * 4.0 - t * 6.0 * warp, 401);
                    let k = warp * (0.08 + 0.3 * swirl) * (1.0 - (r * 1.3).min(1.0)) * fade_in;
                    cv.tint(x, y, sc.pal.blue.lerp(Rgb(120, 160, 255), 0.5), k);
                }
            }
        }

        // the stars, streaked by the speed
        let streak = (v * 0.09).min(0.5);
        for s in &mut self.stars {
            s.z -= v * dt;
            if s.z <= 0.02 {
                s.x = self.rng.range(-1.0, 1.0);
                s.y = self.rng.range(-1.0, 1.0);
                s.z = 1.0;
            }
            let p = |z: f32| (cx + s.x / z * fx * 0.35, cy + s.y / z * fy * 0.35);
            let (x1, y1) = p(s.z);
            if x1 < -1.0 || y1 < -1.0 || x1 > cols || y1 > rows {
                continue;
            }
            let near = (1.0 - s.z).powi(2);
            let a = (0.3 + 0.7 * near.sqrt()) * fade_in;
            if streak > 0.02 {
                let (x0, y0) = p((s.z + streak).min(1.2));
                cv.line((x0, y0), (x1, y1), 1.0, s.col, (a * 1.3).min(1.0), &|_, _| true);
                cv.puta(x1.round() as i32, y1.round() as i32, '•', s.col, a);
            } else {
                let ch = if near > 0.6 { '•' } else if near > 0.25 { '∙' } else { '·' };
                cv.puta(x1.round() as i32, y1.round() as i32, ch, s.col, a);
            }
        }

        // the drop-out: a white flash
        let flash = if t > arrive { (-(t - arrive) * 3.5).exp() } else { smooth(arrive - 0.3, arrive, t) };
        if flash > 0.01 {
            for y in 0..sc.rows {
                for x in 0..sc.cols {
                    cv.tint(x, y, Rgb(235, 242, 255), flash * 0.55);
                }
            }
        }

        // the letters: rushing in from far away, then pulled into streaks
        let come = smooth(arrive - 0.35, arrive + 0.5, t);
        if come <= 0.0 {
            return;
        }
        let zoom = 0.15 + 0.85 * ease_out(come);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let h = gh(g, 402);
            let (gx, gy) = (g.x as f32 + 0.5 - cx, g.y as f32 + 0.5 - cy);
            let pull = smooth(0.05 + h * 0.25, 0.5 + h * 0.3, out);
            let k = zoom * (1.0 + pull * pull * 6.0);
            let (x, y) = (cx + gx * k, cy + gy * k);
            let glow = (-(t - arrive).max(0.0) * 1.5).exp();
            let col = f.lerp(Rgb(255, 255, 255), glow * 0.6 + pull * 0.4);
            let a = sc.a(i) * come * (1.0 - pull);
            if pull > 0.02 {
                let tail = (cx + gx * (k - pull * 2.0).max(zoom), cy + gy * (k - pull * 2.0).max(zoom));
                cv.line(tail, (x, y), 1.0, col, a * 0.7, &|_, _| true);
            }
            if pull < 0.15 {
                sc.put(cv, g, x.round() as i32, y.round() as i32, col, b, a);
            } else {
                cv.puta(x.round() as i32, y.round() as i32, '•', col, a);
            }
        }
    }
}
