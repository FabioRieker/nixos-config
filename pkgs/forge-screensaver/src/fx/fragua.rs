//! Fragua: cold dark metal heats from the bottom up, red to white; each
//! hammer blow flashes, rings out and throws sparks; then it cools to the
//! wallpaper colour, and at the end it is quenched in steam.

use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Fragua {
    tm: Tm,
    hits: Vec<(f32, f32, f32)>,
    next_hit: usize,
    sparks: Vec<Part>,
    steam: Vec<Part>,
    rng: Rng,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x66726167);
    let n = 4;
    let hits = (0..n)
        .map(|k| {
            let t = tm.enter * (0.5 + 0.17 * k as f32) + rng.range(-0.1, 0.1);
            let (x, y) = sc
                .text
                .glyphs
                .get(rng.below(sc.text.glyphs.len()))
                .map(|g| (g.x as f32, g.y as f32))
                .unwrap_or((sc.cols as f32 / 2.0, sc.rows as f32 / 2.0));
            (t, x, y)
        })
        .collect();
    Box::new(Fragua { tm, hits, next_hit: 0, sparks: Vec::new(), steam: Vec::new(), rng })
}

impl Effect for Fragua {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let last_hit = self.hits.last().map(|h| h.0).unwrap_or(tm.enter);
        // the forge's glow under everything
        let glow_k = smooth(0.0, tm.enter * 0.6, t) * (1.0 - smooth(last_hit + 1.0, tm.hold, t) * 0.75) * (1.0 - tm.p_out(t));
        if glow_k > 0.01 {
            let (cx, bottom) = (sc.text.cx(), sc.text.y1 as f32 + 3.0);
            for y in (sc.text.y0 - 4).max(0)..sc.rows.min(sc.text.y1 + 8) {
                for x in 0..sc.cols {
                    let d = (((x as f32 - cx) / (sc.text.width() as f32 * 0.6)).powi(2) + ((y as f32 - bottom) / 9.0).powi(2)).sqrt();
                    let v = (1.0 - d).max(0.0).powi(2) * glow_k * (0.85 + 0.15 * noise(x as f32 * 0.2, t * 3.0, 9));
                    cv.tint(x, y, Rgb(120, 25, 5), v * 0.35);
                }
            }
        }

        // hammer blows
        while self.next_hit < self.hits.len() && t >= self.hits[self.next_hit].0 {
            let (_, hx, hy) = self.hits[self.next_hit];
            let n = 70 + self.rng.below(50);
            for _ in 0..n {
                let ang = self.rng.range(-3.05, -0.09);
                let sp = self.rng.range(12.0, 48.0);
                self.sparks.push(Part {
                    x: hx + self.rng.range(-2.0, 2.0),
                    y: hy,
                    vx: ang.cos() * sp,
                    vy: ang.sin() * sp * 0.5,
                    life: self.rng.range(0.5, 1.6),
                    age: 0.0,
                    ch: '*',
                    col: Rgb(255, 230, 160),
                });
            }
            self.next_hit += 1;
        }
        let since_hit = self
            .hits
            .iter()
            .filter(|h| t >= h.0)
            .map(|h| t - h.0)
            .fold(f32::MAX, f32::min);
        let flash = if since_hit < 2.0 { (-since_hit * 7.0).exp() } else { 0.0 };
        let shake = if since_hit < 0.09 { if (since_hit * 90.0) as i32 % 2 == 0 { 1 } else { -1 } } else { 0 };

        // shock ring from the last blow
        if since_hit < 0.7 {
            let h = self.hits.iter().rev().find(|h| t >= h.0).unwrap();
            let r = since_hit * 70.0;
            let a = (1.0 - since_hit / 0.7) * 0.5;
            let steps = (r * 7.0) as i32 + 8;
            for k in 0..steps {
                let ang = k as f32 / steps as f32 * std::f32::consts::TAU;
                let (x, y) = (h.1 + ang.cos() * r, h.2 + ang.sin() * r * 0.5);
                cv.tint(x as i32, y as i32, Rgb(255, 150, 60), a);
            }
        }

        // the metal
        let cool = smooth(last_hit + 0.6, last_hit + 5.0, t);
        let quench = tm.p_out(t);
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let hn = noise(g.x as f32 * 0.15, g.y as f32 * 0.3, 3);
            // heat rises from the bottom of the letters
            let mut h = (t / tm.enter) * 1.35 - (1.0 - g.gy) * 0.45 + hn * 0.2 - 0.1;
            h = h.clamp(0.0, 1.0) * 0.82 + flash * 0.35;
            let hot = heat(0.15 + h * 0.85);
            let cold_metal = Rgb(46, 46, 52);
            let raw = if h < 0.12 { cold_metal.lerp(hot, h / 0.12) } else { hot };
            // cooled: the palette colour, with embers lingering in the cores
            let ember = (1.0 - cool) + cool * 0.25 * (noise(g.x as f32 * 0.3, t * 0.8 + g.y as f32, 5) - 0.6).max(0.0);
            let mut col = f.lerp(raw, ember.clamp(0.0, 1.0) * if cool > 0.0 { 1.0 } else { 1.0 });
            col = col.lerp(Rgb(255, 255, 255), flash * 0.5);
            let mut a = sc.a(i) * smooth(0.0, 1.2, t);
            let mut y = g.y;
            if quench > 0.0 {
                // steel grey, then rising away from the bottom up
                col = col.lerp(Rgb(150, 155, 165), smooth(0.0, 0.35, quench));
                let k = smooth(0.15 + (1.0 - g.gy) * 0.5, 0.45 + (1.0 - g.gy) * 0.5, quench + hn * 0.1);
                a *= 1.0 - k;
                y -= (k * 3.0) as i32;
                if k > 0.05 && k < 0.95 && self.rng.chance(0.012) {
                    self.steam.push(Part {
                        x: g.x as f32,
                        y: g.y as f32,
                        vx: self.rng.range(-1.5, 1.5),
                        vy: self.rng.range(-5.0, -2.0),
                        life: self.rng.range(1.0, 2.5),
                        age: 0.0,
                        ch: '~',
                        col: Rgb(170, 178, 190),
                    });
                }
            }
            let bb = b.map(|b| if g.bg == crate::font::Role::Shade { b.lerp(raw.scale(0.5), ember.min(1.0) * 0.6) } else { b });
            sc.put(cv, g, g.x + shake, y, col, bb, a);
        }

        // small embers drifting up from the hot metal in the hold
        if t > tm.enter && t < tm.hold && self.rng.chance(dt * 6.0) && !sc.text.glyphs.is_empty() {
            let g = sc.text.glyphs[self.rng.below(sc.text.glyphs.len())];
            self.sparks.push(Part {
                x: g.x as f32,
                y: g.y as f32,
                vx: self.rng.range(-2.0, 2.0),
                vy: self.rng.range(-5.0, -2.0),
                life: self.rng.range(0.8, 2.0),
                age: 0.0,
                ch: '·',
                col: Rgb(255, 170, 80),
            });
        }

        for p in &mut self.sparks {
            p.step(dt, 22.0, 0.6);
        }
        self.sparks.retain(|p| p.alive() && p.y < sc.rows as f32 + 1.0);
        for p in &self.sparks {
            let k = p.fade();
            let sp = (p.vx * p.vx + p.vy * p.vy * 4.0).sqrt();
            let ch = if p.ch == '·' {
                '·'
            } else if sp > 30.0 {
                if p.vx.abs() > p.vy.abs() * 2.0 { '-' } else { '\'' }
            } else if k > 0.5 {
                '*'
            } else if k > 0.25 {
                '+'
            } else {
                '.'
            };
            cv.puta(p.x as i32, p.y as i32, ch, heat(0.35 + 0.65 * k), k.sqrt());
        }
        for p in &mut self.steam {
            p.step(dt, -1.0, 0.3);
        }
        self.steam.retain(|p| p.alive());
        for p in &self.steam {
            let k = p.fade();
            let ch = ['~', '≈', '°', '·'][((1.0 - k) * 3.99) as usize];
            cv.puta((p.x + (p.age * 3.0).sin()) as i32, p.y as i32, ch, p.col, k * 0.7);
        }
    }
}
