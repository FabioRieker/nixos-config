//! Bonsái: in a low pot a tree grows branch by branch, leafs out and
//! blossoms; petals drift down while the letters rest beside it. At the
//! end the wind strips the petals and the tree fades.

use super::{Effect, Part, Scene, Tm};
use crate::canvas::Canvas;
use crate::font::Text;
use crate::util::*;

struct Bit {
    x: i32,
    y: i32,
    ch: char,
    t: f32,
    kind: u8, // 0 wood, 1 leaf, 2 blossom
}

struct Bonsai {
    tm: Tm,
    bits: Vec<Bit>,
    pot: (i32, i32, i32),
    text: Text,
    version: u32,
    petals: Vec<Part>,
    rng: Rng,
    tips: Vec<(i32, i32)>,
}

fn area(sc: &Scene) -> (f32, f32, f32, f32) {
    let (c, r) = (sc.cols as f32, sc.rows as f32);
    (c * 0.68, r * 0.46, c * 0.52, r * 0.28)
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x626f6e);
    let text = (sc.relayout)(area(sc));
    let (cols, rows) = (sc.cols, sc.rows);
    let ground = (rows as f32 * 0.84) as i32;
    let px = (cols as f32 * 0.21) as i32;
    let pw = (cols as f32 * 0.06).max(6.0) as i32;
    let mut bits = Vec::new();
    let mut tips = Vec::new();
    let height = rows as f32 * 0.56;
    let grow = tm.enter * 0.5;
    // the trunk: an S-curve, thick at the foot
    let n = height as i32;
    let sway = cols as f32 * 0.025;
    let tx = |s: f32| px as f32 + sway * (s / height * 3.6).sin() + sway * 0.6 * (s / height * 1.3).sin();
    for s in 0..n {
        let sf = s as f32;
        let (x0, x1) = (tx(sf), tx(sf + 1.0));
        let thick = (3.5 * (1.0 - sf / height) + 1.0) as i32;
        let ch = if x1 - x0 > 0.25 { '/' } else if x1 - x0 < -0.25 { '\\' } else { '|' };
        let t = grow * sf / height;
        for k in 0..thick {
            let c = if thick > 1 && k == 0 { if ch == '|' { '(' } else { ch } } else if thick > 1 && k == thick - 1 { if ch == '|' { ')' } else { ch } } else { ch };
            bits.push(Bit { x: x0.round() as i32 - thick / 2 + k, y: ground - 2 - s, ch: c, t, kind: 0 });
        }
    }
    // branches off the trunk, alternating sides, shorter toward the top
    let mut crowns: Vec<(f32, f32, f32, f32)> = Vec::new(); // x, y, radius, time
    let nb = 6;
    for b in 0..nb {
        let h = height * (0.36 + 0.5 * b as f32 / nb as f32) + rng.range(-1.0, 1.0);
        let side = if b % 2 == 0 { -1.0 } else { 1.0 };
        let len = cols as f32 * rng.range(0.07, 0.11) * (1.0 - 0.45 * b as f32 / nb as f32);
        let (mut x, mut y) = (tx(h), (ground - 2) as f32 - h);
        let t0 = grow * h / height;
        let steps = len as i32;
        for s in 0..steps {
            let f = s as f32 / steps as f32;
            let nx = x + side;
            let ny = y - (0.25 + 0.5 * f) * if rng.chance(0.5) { 1.0 } else { 0.0 };
            let ch = if (ny - y).abs() < 0.1 { '_' } else if side > 0.0 { '/' } else { '\\' };
            bits.push(Bit { x: nx.round() as i32, y: ny.round() as i32, ch, t: t0 + grow * 0.4 * f, kind: 0 });
            x = nx;
            y = ny;
            // a twig now and then
            if s > 2 && rng.chance(0.12) {
                let (mut ux, mut uy) = (x, y);
                for k in 0..rng.range(2.0, 5.0) as i32 {
                    ux += side * 0.5;
                    uy -= 1.0;
                    bits.push(Bit { x: ux.round() as i32, y: uy.round() as i32, ch: if side > 0.0 { '/' } else { '\\' }, t: t0 + grow * 0.4 * f + k as f32 * 0.05, kind: 0 });
                }
                crowns.push((ux, uy, rng.range(2.5, 4.0), t0 + grow * 0.5));
            }
        }
        crowns.push((x, y - 1.0, rng.range(4.5, 7.0), t0 + grow * 0.45));
    }
    crowns.push((tx(height), (ground - 2) as f32 - height, 7.5, grow));
    // foliage: soft clouds of leaves, some in blossom
    for &(cx, cy, r, t0) in &crowns {
        tips.push((cx as i32, cy as i32));
        let (rx, ry) = (r * 2.0, r * 0.7);
        for dy in -(ry as i32) - 1..=(ry as i32) {
            for dx in -(rx as i32)..=(rx as i32) {
                let d = ((dx as f32 / rx).powi(2) + (dy as f32 / ry).powi(2)).sqrt();
                let edge = 0.75 + 0.35 * noise(dx as f32 * 0.4 + cx, dy as f32 * 0.8 + cy, 77);
                if d > edge {
                    continue;
                }
                let blossom = rng.chance(0.3);
                let lt = t0 + d * 1.2 + rng.range(0.0, 0.6);
                bits.push(Bit {
                    x: cx.round() as i32 + dx,
                    y: cy.round() as i32 + dy,
                    ch: if blossom { rng.pick(&['•', '*', '°', 'o']) } else { rng.pick(&['&', '%', '♣', '#', '@', '&']) },
                    t: if blossom { lt + tm.enter * 0.25 } else { lt },
                    kind: if blossom { 2 } else { 1 },
                });
            }
        }
    }
    // leaves are drawn after the wood
    bits.sort_by_key(|b| b.kind);
    Box::new(Bonsai { tm, bits, pot: (px, ground, pw), text, version: sc.version, petals: Vec::new(), rng, tips })
}

impl Effect for Bonsai {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        if sc.version != self.version {
            self.text = (sc.relayout)(area(sc));
            self.version = sc.version;
        }
        let wood = Rgb(150, 100, 60).lerp(sc.pal.main, 0.15);
        let leaf = sc.pal.green.lerp(Rgb(70, 140, 70), 0.4);
        let pink = Rgb(255, 170, 200).lerp(sc.pal.magenta, 0.25);
        let a0 = smooth(0.0, 1.5, t);
        // ground and pot
        let (px, gy, pw) = self.pot;
        let clay = sc.pal.second.lerp(Rgb(120, 70, 50), 0.6);
        for x in (px - pw - 6).max(0)..(px + pw + 8).min(sc.cols) {
            cv.puta(x, gy - 1, '▁', clay.lerp(sc.pal.bg, 0.3), a0 * 0.8);
        }
        cv.puta(px - pw, gy, '\\', clay, a0);
        cv.puta(px + pw + 1, gy, '/', clay, a0);
        for x in px - pw + 1..=px + pw {
            cv.puta(x, gy, '▄', clay.lerp(sc.pal.bg, 0.2), a0);
            cv.puta(x, gy + 1, '▀', clay.lerp(sc.pal.bg, 0.45), a0);
        }
        cv.puta(px - pw + 1, gy + 1, '\\', clay, a0 * 0.8);
        cv.puta(px + pw, gy + 1, '/', clay, a0 * 0.8);
        for x in px - pw - 1..=px + pw + 2 {
            cv.puta(x, gy - 2, if x % 3 == 0 { '·' } else { '.' }, Rgb(90, 80, 60), a0 * 0.6);
        }

        // the tree, fading tips first at the end
        let n = self.bits.len().max(1) as f32;
        for (k, b) in self.bits.iter().enumerate() {
            let g = (t - b.t) / 0.25;
            if g <= 0.0 {
                continue;
            }
            let (col, ch) = match b.kind {
                0 => (wood, b.ch),
                1 => (leaf.lerp(Rgb(200, 230, 120), hf(b.x, b.y, 1) * 0.3), b.ch),
                _ => (pink.lerp(Rgb(255, 240, 245), hf(b.x, b.y, 2) * 0.4), b.ch),
            };
            let gone = if b.kind == 0 { smooth(0.4 + 0.4 * (1.0 - k as f32 / n), 1.0, out) } else { smooth(0.0, 0.5, out - hf(b.x, b.y, 3) * 0.3) };
            let (mut x, mut y) = (b.x, b.y);
            if b.kind > 0 && out > 0.0 {
                let w = (out - hf(b.x, b.y, 3) * 0.3).max(0.0);
                x += (w * w * 60.0) as i32;
                y += (w * 6.0 * (hf(b.x, b.y, 4) - 0.3)) as i32;
            }
            // a light sway in the crown
            if b.kind > 0 {
                x += ((t * 0.8 + b.y as f32 * 0.3).sin() * 0.6).round() as i32;
            }
            cv.puta(x, y, ch, col, clamp01(g) * (1.0 - gone));
        }

        // petals
        if t > tm.enter * 0.9 && t < tm.hold + 2.0 && self.rng.chance(dt * 5.0) && !self.tips.is_empty() {
            let (x, y) = self.tips[self.rng.below(self.tips.len())];
            self.petals.push(Part { x: x as f32 + self.rng.range(-4.0, 4.0), y: y as f32, vx: self.rng.range(1.0, 4.0), vy: self.rng.range(1.5, 3.0), life: self.rng.range(4.0, 8.0), age: 0.0, ch: '\'', col: pink });
        }
        let wind = 1.0 + 12.0 * smooth(0.0, 0.5, out);
        for p in &mut self.petals {
            p.x += p.vx * wind * dt + (p.age * 2.0).sin() * 0.05;
            p.y += p.vy * dt;
            p.age += dt;
        }
        self.petals.retain(|p| p.alive() && p.y < gy as f32);
        for (k, p) in self.petals.iter().enumerate() {
            let ch = [',', '\'', '`', '.'][(p.age * 3.0) as usize % 4];
            cv.puta(p.x as i32, p.y as i32, ch, p.col, p.fade().min(1.0) * if k % 2 == 0 { 1.0 } else { 0.7 });
        }

        // the letters beside the tree
        let ta = smooth(tm.enter * 0.55, tm.enter, t) * (1.0 - smooth(0.2, 0.8, out));
        for g in &self.text.glyphs {
            let (f, b) = sc.colors(g);
            let k = smooth(0.0, 0.25, ta - g.gx * 0.3 + 0.3);
            sc.put(cv, g, g.x, g.y, f, b, k * ta.min(1.0) * if ta > 0.0 { 1.0 } else { 0.0 });
        }
    }
}
