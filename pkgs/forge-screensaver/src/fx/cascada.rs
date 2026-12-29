//! Cascada: water spills over a rock lip and falls the height of the
//! screen between two cliffs into a pool of foam. The curtain parts round
//! the letters, which stand wet and shining in the falling water, spray
//! leaping off their tops. At the end a last surge washes the letters down
//! and the fall runs dry.

use super::kit::gh;
use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Cascada {
    tm: Tm,
    spray: Vec<Part>,
    rng: Rng,
    water: Rgb,
    deep: Rgb,
    rock: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let water = Rgb(150, 205, 235).lerp(sc.pal.cyan, 0.25);
    let deep = Rgb(18, 52, 78).lerp(sc.pal.blue, 0.2);
    let rock = Rgb(52, 50, 54).lerp(sc.pal.bg, 0.3);
    Box::new(Cascada { tm, spray: Vec::new(), rng: Rng::new(sc.seed ^ 0x63617363), water, deep, rock })
}

const SPEED: f32 = 24.0;

impl Effect for Cascada {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let pool = rows - (rows / 9).max(3);
        let begin = smooth(0.0, 1.0, t) * (1.0 - smooth(0.85, 1.0, out));
        // the water: the front of the first flow, and the back of the last
        let front = (t - 0.6) * SPEED;
        let dry_at = tm.hold + (tm.len - tm.hold) * 0.45;
        let back = (t - dry_at) * SPEED;
        let part = smooth(tm.enter * 0.35, tm.enter * 0.8, t);
        // the last surge, which washes the letters away
        let surge = (t - tm.hold - (tm.len - tm.hold) * 0.12) * SPEED * 0.7;

        // the cliffs on each side and the lip at the top
        let side = |y: i32, s: u32| (cols as f32 * 0.09 + 5.0 * noise(y as f32 * 0.12, 0.0, s) + 2.0 * noise(y as f32 * 0.5, 1.0, s)) as i32;
        for y in 0..rows {
            let (l, r) = (side(y, 421), side(y, 422));
            for x in (0..l).chain(cols - r..cols) {
                let n = fbm(x as f32 * 0.25, y as f32 * 0.4, 423, 3);
                let edge = x == l - 1 || x == cols - r;
                let col = self.rock.lerp(Rgb(98, 96, 90), n * 0.6).lerp(sc.pal.green.scale(0.4), smooth(0.6, 0.8, fbm(x as f32 * 0.1, y as f32 * 0.2, 424, 2)) * 0.5);
                cv.tint(x, y, col, begin);
                let ch = if edge { '▓' } else if n > 0.6 { '▒' } else if n > 0.45 { '░' } else { ' ' };
                if ch != ' ' {
                    cv.puta(x, y, ch, col.lerp(Rgb(150, 145, 135), 0.25), begin * 0.8);
                }
            }
        }
        for x in 0..cols {
            let lip = 1 + (noise(x as f32 * 0.2, 2.0, 425) * 2.0) as i32;
            for y in 0..lip {
                cv.tint(x, y, self.rock.scale(0.8), begin);
                cv.puta(x, y, '▀', self.rock.lerp(Rgb(120, 118, 110), 0.3), begin);
            }
        }

        // the falling curtain
        let tb = &sc.text;
        for x in 0..cols {
            let (l, r) = (side(0, 421), side(0, 422));
            if x < l || x >= cols - r {
                continue;
            }
            let sp = SPEED * (0.85 + 0.3 * noise(x as f32 * 0.3, 5.0, 426));
            let thin = 0.35 + 0.65 * noise(x as f32 * 0.08, t * 0.1, 427);
            let mut shadow = 0;
            for y in 2..pool {
                let yf = y as f32;
                if yf > front || yf < back {
                    continue;
                }
                if x < side(y, 421) || x >= cols - side(y, 422) {
                    continue;
                }
                // the letters part the water: none on them and less below
                if tb.is_glyph(x, y) && part > 0.0 && yf > surge.min(1e9) {
                    shadow = 4;
                    continue;
                }
                let sparse = if shadow > 0 {
                    shadow -= 1;
                    part * 0.7
                } else {
                    0.0
                };
                let p = yf - t * sp;
                let v = noise(x as f32 * 0.9, p * 0.22, 428) * thin * (1.0 - sparse);
                let near_front = (1.0 - (front - yf) / 6.0).max(0.0);
                let bright = v + near_front * 0.4;
                cv.tint(x, y, self.deep.lerp(self.water, 0.15 + bright * 0.25), begin * (0.6 + 0.3 * thin) * (1.0 - sparse * 0.6));
                let ch = if bright > 0.72 { '┃' } else if bright > 0.55 { '│' } else if bright > 0.42 { '╎' } else if bright > 0.32 { '¦' } else { ' ' };
                if ch != ' ' {
                    cv.puta(x, y, ch, self.water.lerp(Rgb(255, 255, 255), (bright - 0.5).max(0.0)), begin * (0.35 + bright * 0.65));
                }
            }
        }

        // the pool, churning where the water lands
        for y in pool..rows {
            for x in 0..cols {
                let k = (y - pool) as f32 / (rows - pool).max(1) as f32;
                let w = noise(x as f32 * 0.15 - t * 0.6 * (1.0 - k), y as f32 * 0.8 + t * 0.3, 429);
                let falling = (front > pool as f32 && back < pool as f32) as i32 as f32;
                cv.tint(x, y, self.deep.lerp(self.water, 0.1 + 0.15 * w + 0.2 * (1.0 - k) * falling), begin);
                let ch = if y == pool && falling > 0.0 && hf(x, (t * 12.0) as i32, 430) > 0.4 { '°' } else if w > 0.62 { '≈' } else if w > 0.5 { '~' } else { ' ' };
                if ch != ' ' {
                    cv.puta(x, y, ch, self.water.lerp(Rgb(255, 255, 255), if y == pool { 0.6 } else { 0.1 }), begin * (0.3 + 0.5 * w));
                }
            }
            // mist rising off the pool
            if y == pool {
                for x in 0..cols {
                    for k in 1..5 {
                        let m = noise(x as f32 * 0.1, (pool - k) as f32 * 0.5 - t * 0.8, 431);
                        cv.tint(x, pool - k, Rgb(220, 235, 245), m * 0.12 * (1.0 - k as f32 / 5.0) * begin * (front > pool as f32 && back < pool as f32) as i32 as f32);
                    }
                }
            }
        }

        // spray off the tops of the letters
        if part > 0.3 && out < 0.3 {
            for g in &sc.text.glyphs {
                if !g.small && !tb.is_glyph(g.x, g.y - 1) && (g.y as f32) < front && self.rng.chance(dt * 0.25) {
                    let up = self.rng.range(2.0, 6.0);
                    self.spray.push(Part { x: g.x as f32, y: g.y as f32 - 1.0, vx: self.rng.range(-5.0, 5.0), vy: -up, life: self.rng.range(0.3, 0.8), age: 0.0, ch: if self.rng.chance(0.5) { '·' } else { '°' }, col: self.water });
                }
            }
        }
        for p in &mut self.spray {
            p.step(dt, 30.0, 0.5);
        }
        self.spray.retain(|p| p.alive());
        for p in &self.spray {
            cv.puta(p.x.round() as i32, p.y.round() as i32, p.ch, p.col.lerp(Rgb(255, 255, 255), 0.5), p.fade() * begin);
        }

        // the letters, wet: glints run down them with the water
        if part <= 0.0 {
            return;
        }
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let wash = ((surge - g.y as f32) / 8.0).clamp(0.0, 1.0);
            let h = gh(g, 432);
            let fall = wash * wash * (6.0 + h * 10.0);
            let glint = noise(g.x as f32 * 0.9, (g.y as f32 - t * SPEED * 0.6) * 0.25, 433);
            let col = f.lerp(self.water.lerp(Rgb(255, 255, 255), 0.6), smooth(0.62, 0.8, glint) * 0.55);
            let a = sc.a(i) * part * (1.0 - wash) * begin;
            let y = (g.y as f32 + fall).round() as i32;
            if wash > 0.1 {
                super::kit::put_as(cv, g, g.x, y, if h > 0.5 { '│' } else { '╎' }, self.water.lerp(f, 0.5), b, a);
            } else {
                sc.put(cv, g, g.x, y, col, b, a);
            }
        }
    }
}
