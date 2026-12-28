//! Katana: leaves blown by the wind; the letters are brushed in, a bright
//! cut crosses them, the two halves slide apart along the cut and close
//! again; at the end a gust takes the letters away as leaves.

use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const LEAVES: &[char] = &['❧', '~', '•', '❧', '·', '\'', ',', '`'];

struct Katana {
    tm: Tm,
    leaves: Vec<Part>,
    rng: Rng,
    cut_t: f32,
    /// cut direction (unit, in square units: x, y*2) and a point on it
    dir: (f32, f32),
    c: (f32, f32),
    side: Vec<f32>,
    gone: Vec<f32>,
    leaf_cols: Vec<Rgb>,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x6b61);
    let leaf_cols = vec![sc.pal.red, sc.pal.yellow, sc.pal.main, sc.pal.red.lerp(sc.pal.yellow, 0.5), sc.pal.second];
    let n = (sc.cols * sc.rows / 55).clamp(60, 900) as usize;
    let leaves = (0..n)
        .map(|_| leaf(&mut rng, sc, &leaf_cols, true))
        .collect();
    let slope = rng.range(0.18, 0.42) * if rng.chance(0.5) { 1.0 } else { -1.0 };
    let l = (1.0 + slope * slope).sqrt();
    let dir = (1.0 / l, slope / l);
    let c = (sc.text.cx(), sc.text.cy() * 2.0 + rng.range(-1.0, 1.0));
    let side = sc.text.glyphs.iter().map(|g| cross(dir, c, g.x as f32, g.y as f32)).collect();
    let (x0, w) = (sc.text.x0 as f32, sc.text.width() as f32);
    let gone = sc
        .text
        .glyphs
        .iter()
        .map(|g| tm.hold + (tm.len - tm.hold) * (0.05 + 0.45 * (g.x as f32 - x0) / w + rng.range(0.0, 0.12)))
        .collect();
    let cut_t = tm.enter + (tm.hold - tm.enter) * 0.22;
    Box::new(Katana { tm, leaves, rng, cut_t, dir, c, side, gone, leaf_cols })
}

fn cross(dir: (f32, f32), c: (f32, f32), x: f32, y: f32) -> f32 {
    let (px, py) = (x - c.0, y * 2.0 - c.1);
    dir.0 * py - dir.1 * px
}

fn leaf(rng: &mut Rng, sc: &Scene, cols: &[Rgb], anywhere: bool) -> Part {
    let x = if anywhere { rng.range(0.0, sc.cols as f32) } else { rng.range(-12.0, -1.0) };
    Part {
        x,
        y: rng.range(0.0, sc.rows as f32),
        vx: rng.range(6.0, 16.0),
        vy: rng.range(-0.6, 0.6),
        life: rng.range(0.0, 6.28),
        age: rng.range(0.0, 1.0),
        ch: rng.pick(LEAVES),
        col: rng.pick(cols).lerp(sc.pal.bg, rng.range(0.0, 0.35)),
    }
}

impl Effect for Katana {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        // wind: picks up in the entrance, calmer in the hold, a gust at the end
        let wind = 0.6 + 0.8 * (1.0 - tm.p_in(t)) + 2.2 * smooth(tm.hold, tm.hold + 2.0, t) + 0.3 * (t * 0.7).sin();
        let leaf_a = smooth(0.0, 2.0, t);
        for i in 0..self.leaves.len() {
            let l = &mut self.leaves[i];
            l.life += dt * 2.0;
            l.x += l.vx * wind * dt;
            l.y += (l.vy + 0.9 * (l.life + l.x * 0.05).sin()) * dt;
            if l.x > sc.cols as f32 + 2.0 || l.y < -2.0 || l.y > sc.rows as f32 + 2.0 {
                *l = leaf(&mut self.rng, sc, &self.leaf_cols, false);
            }
            let l = &self.leaves[i];
            let ch = LEAVES[((l.life * 1.3) as usize + i) % LEAVES.len()];
            cv.puta(l.x as i32, l.y as i32, ch, l.col, leaf_a);
        }

        let (x0, w) = (sc.text.x0 as f32, sc.text.width() as f32);
        // the brush: a soft front sweeping left to right
        let front = x0 - 6.0 + (w + 12.0) * ease_io((t - tm.enter * 0.25) / (tm.enter * 0.7));
        // the cut: blade crosses in 0.22 s, halves part, wait, close
        let ct = t - self.cut_t;
        let part = if ct < 0.22 {
            0.0
        } else if ct < 1.1 {
            ease_out((ct - 0.22) / 0.88)
        } else if ct < 1.8 {
            1.0
        } else {
            1.0 - ease_io((ct - 1.8) / 0.9)
        };
        let slide = 2.6 * part;
        let edge_hot = (-(ct - 0.22).max(0.0) * 2.5).exp() * if ct > 0.0 { 1.0 } else { 0.0 };
        let rejoin_glint = if ct > 2.6 && ct < 3.4 { ((ct - 2.6) / 0.8 * std::f32::consts::PI).sin() } else { 0.0 };
        let white = Rgb(255, 250, 240);

        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (mut f, b) = sc.colors(g);
            let mut a = sc.a(i) * smooth(-4.0, 1.0, front - g.x as f32);
            // freshly brushed: a white flash that settles
            let fresh = (1.0 - (front - g.x as f32) / 8.0).clamp(0.0, 1.0) * if t < tm.enter + 0.5 { 1.0 } else { 0.0 };
            f = f.lerp(white, fresh * 0.6);
            let s = self.side.get(i).copied().unwrap_or(0.0);
            let sgn = if s >= 0.0 { 1.0 } else { -1.0 };
            let (mut x, mut y) = (g.x as f32, g.y as f32);
            if t >= tm.hold {
                // blown away as leaves
                let tg = self.gone.get(i).copied().unwrap_or(tm.hold);
                let k = (t - tg).max(0.0);
                if k > 0.0 {
                    let h = hf(g.x, g.y, 7);
                    x += 14.0 * k * k * (0.6 + h) + 3.0 * k;
                    y += (k * 3.0 + h * 6.0).sin() * 2.0 * k - k * k * (h - 0.4);
                    let ch = LEAVES[(h * 8.0) as usize % LEAVES.len()];
                    let col = f.lerp(self.leaf_cols[(h * 5.0) as usize % 5], smooth(0.0, 0.6, k));
                    cv.puta(x.round() as i32, y.round() as i32, if k > 0.25 { ch } else { g.ch }, col, a * (1.0 - smooth(0.8, 2.6, k)));
                    continue;
                }
            } else if t > self.cut_t {
                x += self.dir.0 * slide * sgn * 1.6;
                y += self.dir.1 * slide * sgn * 0.8 - sgn * part * 0.45;
                let near = (1.0 - s.abs() / 2.0).max(0.0);
                f = f.lerp(white, near * (edge_hot * 0.9 + rejoin_glint * 0.8));
            }
            a = a.clamp(0.0, 1.0);
            sc.put(cv, g, x.round() as i32, y.round() as i32, f, b, a);
        }

        // the blade: a bright line drawn across, fading
        if (0.0..0.9).contains(&ct) {
            let head = ease_out(ct / 0.22);
            let span = sc.cols as f32 * 0.5;
            let (cx, cy) = (self.c.0, self.c.1 / 2.0);
            let a = (cx - self.dir.0 * span, cy - self.dir.1 * span / 2.0);
            let bpt = (cx + self.dir.0 * span, cy + self.dir.1 * span / 2.0);
            let fade = 1.0 - smooth(0.22, 0.9, ct);
            cv.line(a, bpt, head, white.lerp(sc.pal.main, 0.2), fade, &|_, _| true);
            let hx = a.0 + (bpt.0 - a.0) * head;
            let hy = a.1 + (bpt.1 - a.1) * head;
            cv.puta(hx as i32, hy as i32, '◆', white, fade);
        }
    }
}
