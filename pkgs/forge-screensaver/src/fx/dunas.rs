//! Dunas: over a desert of dunes the wind carries sand that settles into
//! the letters; gusts lift a few grains; at the end the wind erodes the
//! letters grain by grain and drops them onto the dunes.

use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const GRAINS: &[char] = &['.', '·', ',', '\'', ':'];

struct Grain {
    sx: f32,
    sy: f32,
    delay: f32,
    dur: f32,
    wob: f32,
    out: f32,
}

struct Dunas {
    tm: Tm,
    grains: Vec<Grain>,
    air: Vec<Part>,
    rng: Rng,
    sand: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x64756e);
    let (x0, w) = (sc.text.x0 as f32, sc.text.width() as f32);
    let grains = sc
        .text
        .glyphs
        .iter()
        .map(|g| {
            let fx = (g.x as f32 - x0) / w;
            Grain {
                sx: rng.range(-40.0, -2.0),
                sy: g.y as f32 + rng.range(-10.0, 10.0),
                delay: tm.enter * (0.12 + 0.45 * fx + rng.range(0.0, 0.12)),
                dur: rng.range(2.2, 3.4),
                wob: rng.range(0.0, 6.28),
                out: tm.hold + (tm.len - tm.hold) * (0.05 + 0.5 * fx + rng.range(0.0, 0.15)),
            }
        })
        .collect();
    let sand = sc.pal.yellow.lerp(sc.pal.main, 0.45).lerp(Rgb(214, 170, 110), 0.35);
    let air = (0..(sc.cols * sc.rows / 90).clamp(40, 500))
        .map(|_| Part { x: rng.range(0.0, sc.cols as f32), y: rng.range(0.0, sc.rows as f32), vx: rng.range(10.0, 25.0), vy: 0.0, life: 0.0, age: rng.range(0.0, 6.0), ch: rng.pick(GRAINS), col: sand })
        .collect();
    Box::new(Dunas { tm, grains, air, rng, sand })
}

fn ridge(x: f32, k: usize, t: f32, rows: f32) -> f32 {
    let base = [0.74, 0.82, 0.9][k];
    let amp = [3.2, 2.6, 2.0][k];
    let f = [0.035, 0.05, 0.07][k];
    rows * base - amp * ((x * f + k as f32 * 2.1 + t * 0.03).sin() + 0.6 * (x * f * 2.3 + k as f32).sin()) - 2.5 * fbm(x * 0.03, k as f32 * 7.0, 41, 3)
}

impl Effect for Dunas {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let rows = sc.rows as f32;
        let land_a = smooth(0.0, 2.5, t);
        // dunes, far to near, darker in the troughs
        for x in 0..sc.cols {
            for k in 0..3 {
                let top = ridge(x as f32, k, t, rows);
                let shade = [0.55, 0.42, 0.3][k];
                let col = self.sand.lerp(sc.pal.bg, 1.0 - shade);
                for y in (top.ceil() as i32).max(0)..sc.rows {
                    let depth = (y as f32 - top) / 6.0;
                    cv.tint(x, y, col, land_a * (0.75 - depth.min(1.0) * 0.35));
                    let h = hash(x, y, k as u32);
                    let ch = if y == top.ceil() as i32 {
                        if (top - top.floor()) > 0.5 { '_' } else { '‾' }
                    } else if h % 11 == 0 {
                        '.'
                    } else if h % 29 == 0 {
                        '·'
                    } else {
                        ' '
                    };
                    let lit = if y == top.ceil() as i32 { 2.2 } else { 1.5 };
                    if ch != ' ' {
                        cv.puta(x, y, ch, col.scale(lit), land_a);
                    } else if let Some(c) = cv.at(x, y) {
                        c.ch = ' ';
                    }
                }
            }
        }
        // sand in the air
        let wind = 1.0 + 1.5 * smooth(tm.hold, tm.hold + 2.0, t);
        for p in &mut self.air {
            p.x += p.vx * wind * dt;
            p.age += dt;
            p.y += (p.age * 1.7 + p.vx).sin() * 0.6 * dt;
            if p.x > sc.cols as f32 {
                p.x -= sc.cols as f32 + 4.0;
                p.y = self.rng.range(0.0, rows);
            }
            cv.puta(p.x as i32, p.y as i32, p.ch, self.sand, 0.35 * land_a);
        }

        // the letters
        let gust_band = (t * 0.33).floor();
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let f = f.lerp(self.sand, 0.18);
            let a = sc.a(i);
            let gr = match self.grains.get(i) {
                Some(gr) => gr,
                None => {
                    sc.put(cv, g, g.x, g.y, f, b, a);
                    continue;
                }
            };
            let k = (t - gr.delay) / gr.dur;
            if k <= 0.0 {
                continue;
            }
            if k < 1.0 {
                // in flight from the left, curling as it slows
                let e = ease_out(k);
                let x = lerp(gr.sx, g.x as f32, e);
                let y = lerp(gr.sy, g.y as f32, e) + (gr.wob + k * 9.0).sin() * 3.0 * (1.0 - e);
                let ch = if k > 0.85 { g.ch } else { GRAINS[(gr.wob * 10.0) as usize % GRAINS.len()] };
                cv.puta(x.round() as i32, y.round() as i32, ch, self.sand.lerp(f, e), 0.5 + 0.5 * e);
                continue;
            }
            let ot = t - gr.out;
            if t >= tm.hold && ot > 0.0 {
                // eroded: blown right and down onto the dunes
                let x = g.x as f32 + 10.0 * ot + 9.0 * ot * ot;
                let y = g.y as f32 + 1.5 * ot * ot + (gr.wob + ot * 6.0).sin() * 0.8;
                let ground = ridge(x, 1, t, rows);
                if y < ground && ot < 3.0 {
                    cv.puta(x as i32, y as i32, GRAINS[(gr.wob * 7.0) as usize % GRAINS.len()], self.sand.lerp(f, (1.0 - ot).max(0.0)), 0.8 * (1.0 - ot / 3.0));
                }
                continue;
            }
            // a gust lifts a few grains off and sets them back
            let band = hf(g.y / 3, gust_band as i32, 4);
            let lift = if t > tm.enter && t < tm.hold && band > 0.82 {
                let ph = (t * 0.33).fract();
                (ph * std::f32::consts::PI).sin().max(0.0) * (hf(g.x, g.y, 9) - 0.6).max(0.0) * 8.0
            } else {
                0.0
            };
            if lift > 0.3 {
                cv.puta(g.x + lift as i32, g.y - (lift * 0.3) as i32, '·', self.sand, 0.8);
                cv.puta(g.x, g.y, g.ch, f.lerp(sc.pal.bg, 0.4), a);
            } else {
                sc.put(cv, g, g.x, g.y, f, b, a);
            }
        }
    }
}
