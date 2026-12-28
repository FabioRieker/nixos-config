//! Sumi-e: drops of ink fall on the paper and spread; a brush then draws
//! each letter stroke by stroke and the ink blooms into it. At the end the
//! ink thins away like water on paper.

use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Drop {
    x: f32,
    y: f32,
    t: f32,
    r: f32,
    seed: u32,
}

struct Sumi {
    tm: Tm,
    drops: Vec<Drop>,
    /// per glyph: when the brush reaches it
    reveal: Vec<f32>,
    /// the brush path (cells) with the time it is at each point
    path: Vec<(f32, f32, f32)>,
    paper: Vec<Rgb>,
    rng: Rng,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x73756d69);
    let mut drops = Vec::new();
    for k in 0..7 {
        let x = rng.range(sc.cols as f32 * 0.08, sc.cols as f32 * 0.92);
        let y = if k < 2 {
            rng.range(sc.text.y0 as f32 - 2.0, sc.text.y1 as f32 + 2.0)
        } else {
            rng.range(sc.rows as f32 * 0.1, sc.rows as f32 * 0.9)
        };
        drops.push(Drop { x, y, t: tm.enter * (0.02 + 0.06 * k as f32) + rng.range(0.0, 0.3), r: rng.range(9.0, 22.0), seed: rng.u64() as u32 });
    }
    // the brush: stroke by stroke in reading order
    let mut strokes: Vec<&Vec<(f32, f32)>> = sc.text.strokes.iter().collect();
    strokes.sort_by(|a, b| a[0].0.partial_cmp(&b[0].0).unwrap_or(std::cmp::Ordering::Equal));
    let total: f32 = strokes
        .iter()
        .map(|s| s.windows(2).map(|w| ((w[1].0 - w[0].0).powi(2) + ((w[1].1 - w[0].1) * 2.0).powi(2)).sqrt()).sum::<f32>() + 6.0)
        .sum::<f32>()
        .max(1.0);
    let (t0, span) = (tm.enter * 0.3, tm.enter * 0.62);
    let mut path = Vec::new();
    let mut acc = 0.0;
    for s in strokes {
        acc += 6.0; // lifting the brush between strokes
        for w in s.windows(2) {
            let d = ((w[1].0 - w[0].0).powi(2) + ((w[1].1 - w[0].1) * 2.0).powi(2)).sqrt();
            let n = (d / 0.7).ceil().max(1.0) as i32;
            for k in 0..n {
                let f = k as f32 / n as f32;
                path.push((w[0].0 + (w[1].0 - w[0].0) * f, w[0].1 + (w[1].1 - w[0].1) * f, t0 + span * (acc + d * f) / total));
            }
            acc += d;
        }
    }
    let reveal = sc
        .text
        .glyphs
        .iter()
        .map(|g| {
            if g.small {
                return tm.enter * 0.95 + g.gx * 0.8;
            }
            let mut best = (f32::MAX, tm.enter);
            for &(x, y, t) in &path {
                let d = (x - g.x as f32 - 0.5).powi(2) + ((y - g.y as f32 - 0.5) * 2.0).powi(2);
                if d < best.0 {
                    best = (d, t);
                }
            }
            best.1 + best.0.sqrt() * 0.03
        })
        .collect();
    // paper fibres: a faint texture, warm
    let warm = sc.pal.bg.lerp(Rgb(60, 52, 40), 0.35);
    let paper = (0..sc.rows * sc.cols)
        .map(|i| {
            let (x, y) = ((i % sc.cols) as f32, (i / sc.cols) as f32);
            let v = fbm(x * 0.09, y * 0.35, 11, 3) * 0.7 + 0.3 * noise(x * 0.6, y * 0.1, 12);
            sc.pal.bg.lerp(warm, v * 0.55)
        })
        .collect();
    Box::new(Sumi { tm, drops, reveal, path, paper, rng })
}

impl Effect for Sumi {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let paper_a = smooth(0.0, 1.5, t);
        for (i, c) in cv.cells.iter_mut().enumerate() {
            if let Some(p) = self.paper.get(i) {
                c.bg = sc.pal.bg.lerp(*p, paper_a);
            }
        }
        let ink = sc.pal.second.lerp(sc.pal.shade, 0.35);

        // drops: fall, land, spread with a ragged edge, dry to a stain
        for d in &self.drops {
            let fall = 0.45;
            let lt = t - d.t;
            if lt < 0.0 {
                continue;
            }
            if lt < fall {
                let y = d.y * ease_in(lt / fall);
                cv.puta(d.x as i32, y as i32, '│', ink.lerp(sc.pal.text, 0.5), 0.9);
                cv.puta(d.x as i32, y as i32 - 1, '╎', ink, 0.4);
                continue;
            }
            let st = lt - fall;
            let r = d.r * (1.0 - (-st * 2.2).exp());
            let dry = smooth(0.0, 5.0, st) * 0.55;
            let gone = smooth(0.0, 0.8, out);
            let (x0, x1) = ((d.x - r * 1.3) as i32, (d.x + r * 1.3) as i32 + 1);
            let (y0, y1) = ((d.y - r * 0.7) as i32, (d.y + r * 0.7) as i32 + 1);
            for y in y0..=y1 {
                for x in x0..=x1 {
                    let (dx, dy) = (x as f32 - d.x, (y as f32 - d.y) * 2.0);
                    let dist = (dx * dx + dy * dy).sqrt();
                    let ang = dy.atan2(dx);
                    let edge = r * (0.7 + 0.45 * noise(ang * 2.0 + 10.0, d.seed as f32 % 97.0, d.seed));
                    let n = noise(x as f32 * 0.4, y as f32 * 0.8, d.seed ^ 5);
                    if dist > edge || n < gone {
                        continue;
                    }
                    let dens = (1.0 - dist / edge).powf(0.6) * (1.0 - dry);
                    let ch = if dist > edge - 0.8 {
                        '░'
                    } else if dens > 0.75 {
                        '▓'
                    } else if dens > 0.45 {
                        '▒'
                    } else {
                        '░'
                    };
                    cv.puta(x, y, ch, ink, (0.25 + dens * 0.45) * (1.0 - gone));
                    if dens > 0.2 {
                        cv.tint(x, y, ink, dens * 0.12 * (1.0 - gone));
                    }
                }
            }
        }

        // the letters bloom where the brush has been
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let rt = *self.reveal.get(i).unwrap_or(&0.0);
            let k = (t - rt) / 0.7;
            if k <= 0.0 {
                continue;
            }
            let (f, b) = sc.colors(g);
            let bloom = clamp01(k);
            let n = noise(g.x as f32 * 0.35, g.y as f32 * 0.7, 21);
            let a = sc.a(i) * bloom * (1.0 - smooth(n * 0.7, n * 0.7 + 0.3, out));
            // wet ink is darker and spreads through ░ ▒ before it settles
            let col = ink.lerp(f, smooth(0.15, 1.0, k * 0.8));
            if bloom < 1.0 && !g.small {
                let ch = if bloom < 0.35 { '░' } else if bloom < 0.7 { '▒' } else { g.ch };
                cv.puta(g.x, g.y, ch, col, a);
                if bloom < 0.5 && (hash(g.x, g.y, 3) & 7) == 0 {
                    cv.puta(g.x + 1, g.y, '░', ink, 0.4 * (1.0 - bloom * 2.0));
                }
            } else {
                sc.put(cv, g, g.x, g.y, col, b, a);
            }
        }

        // the brush tip
        if let Some(&(x, y, _)) = self.path.iter().rev().find(|p| p.2 <= t) {
            let last = self.path.last().map(|p| p.2).unwrap_or(0.0);
            if t < last + 0.3 {
                cv.puta(x.round() as i32, y.round() as i32, '●', sc.pal.text, 0.9);
            }
        }

        // ripples as it thins
        if out > 0.0 {
            for k in 0..3 {
                let (cx, cy) = (sc.text.cx() + (k as f32 - 1.0) * sc.text.width() as f32 * 0.35, sc.text.cy());
                let r = (out * 1.5 - k as f32 * 0.15).max(0.0) * sc.cols as f32 * 0.25;
                let steps = (r * 6.0) as i32 + 6;
                for s in 0..steps {
                    let ang = s as f32 / steps as f32 * std::f32::consts::TAU;
                    cv.puta((cx + ang.cos() * r) as i32, (cy + ang.sin() * r * 0.5) as i32, '·', sc.pal.dim, (1.0 - out) * 0.6);
                }
            }
        }
        // a late drop now and then in the hold
        if t > tm.enter && t < tm.hold && self.rng.chance(0.004) && self.drops.len() < 14 {
            let (x, y) = (self.rng.range(0.0, sc.cols as f32), self.rng.range(0.0, sc.rows as f32));
            self.drops.push(Drop { x, y, t, r: self.rng.range(6.0, 12.0), seed: self.rng.u64() as u32 });
        }
    }
}
