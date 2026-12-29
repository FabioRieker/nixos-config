//! Engranajes: a clockwork of brass gears, meshed tooth to tooth, spins up
//! out of the dark. Driven by it, the letters come in one by one on their
//! plates, sliding from above and below and locking in place with a small
//! jolt. In the hold the gears turn slowly; at the end they race and the
//! plates slide away again in turn.

use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Gear {
    x: f32,
    y: f32,
    r: f32,
    teeth: f32,
    /// turns per turn of the first gear (sign: direction)
    ratio: f32,
    phase: f32,
}

struct Engranajes {
    tm: Tm,
    gears: Vec<Gear>,
    slots: u16,
    brass: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x67656172);
    let (cols, rows) = (sc.cols as f32, sc.rows as f32);
    // a train of gears across the screen, each meshing with the last
    let mut gears: Vec<Gear> = Vec::new();
    let r0 = (rows * rng.range(0.22, 0.3)).max(4.0);
    gears.push(Gear { x: cols * rng.range(0.08, 0.2), y: rows * rng.range(0.35, 0.65), r: r0, teeth: (r0 * 1.6).round(), ratio: 1.0, phase: 0.0 });
    let mut tries = 0;
    while gears.len() < 14 && tries < 400 {
        tries += 1;
        let right = gears.iter().enumerate().max_by(|a, b| a.1.x.partial_cmp(&b.1.x).unwrap()).map(|e| e.0).unwrap_or(0);
        let p = &gears[if rng.chance(0.6) { right } else { rng.below(gears.len()) }];
        let r = (rows * rng.range(0.1, 0.3)).max(3.0);
        let ang = rng.range(-1.2, 1.2) + if rng.chance(0.25) { 3.14159 } else { 0.0 };
        let d = p.r + r + 0.6;
        let (x, y) = (p.x + ang.cos() * d * 2.0, p.y + ang.sin() * d);
        if x < -r || x > cols + r * 2.0 || y < -r * 0.5 || y > rows + r * 0.5 {
            continue;
        }
        if gears.iter().any(|g| ((g.x - x) / 2.0).hypot(g.y - y) < g.r + r - 0.5) {
            continue;
        }
        let teeth = (r * 1.6).round();
        let ratio = -p.ratio * p.teeth / teeth;
        // line the teeth up with the gaps of the neighbour
        let phase = ang + 3.14159 - 3.14159 / teeth + p.teeth / teeth * (ang - p.phase);
        gears.push(Gear { x, y, r, teeth, ratio, phase });
    }
    let slots = sc.text.glyphs.iter().map(|g| g.slot).max().unwrap_or(0) + 1;
    let brass = Rgb(200, 150, 70).lerp(sc.pal.main, 0.3);
    Box::new(Engranajes { tm, gears, slots, brass })
}

impl Engranajes {
    /// How far the first gear has turned by time t (radians).
    fn turn(&self, t: f32) -> f32 {
        let tm = self.tm;
        // fast in the entrance, slow in the hold, racing at the end
        let a = 0.25 * t + 1.6 * tm.enter * 0.5 * smooth(0.0, tm.enter, t).powi(2).min(1.0);
        let e = (t - tm.hold).max(0.0);
        a + e * e * 0.4
    }
}

impl Effect for Engranajes {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let begin = smooth(0.0, 2.0, t) * (1.0 - smooth(0.85, 1.0, out));
        super::kit::sky(sc, cv, Rgb(14, 12, 10), Rgb(26, 20, 14).lerp(sc.pal.bg, 0.3), begin);
        let turn = self.turn(t);

        for g in &self.gears {
            let rot = turn * g.ratio + g.phase;
            let spokes = if g.r > 8.0 { 6.0 } else { 4.0 };
            let x0 = ((g.x - (g.r + 1.5) * 2.0) as i32).max(0);
            let x1 = ((g.x + (g.r + 1.5) * 2.0) as i32).min(cols - 1);
            let y0 = ((g.y - g.r - 1.5) as i32).max(0);
            let y1 = ((g.y + g.r + 1.5) as i32).min(rows - 1);
            for y in y0..=y1 {
                for x in x0..=x1 {
                    let (dx, dy) = ((x as f32 + 0.5 - g.x) / 2.0, y as f32 + 0.5 - g.y);
                    let d = (dx * dx + dy * dy).sqrt();
                    let ang = dy.atan2(dx);
                    let tooth = (g.teeth * (ang - rot)).cos() > 0.1;
                    let outer = g.r + if tooth { 1.0 } else { 0.0 };
                    if d > outer {
                        continue;
                    }
                    // lit from the top left
                    let light = 0.6 + 0.4 * (-(ang + 2.3)).cos().max(-0.5);
                    let rim = d > g.r - 1.3;
                    let hub = d < (g.r * 0.22).max(1.2);
                    let spoke = ((spokes * 0.5 * (ang - rot)).sin().abs() < 0.16 * (g.r / d.max(0.5)).min(3.0)) && d < g.r - 1.0;
                    let (ch, k) = if rim {
                        (if d > g.r { '▓' } else { '█' }, 1.0)
                    } else if hub {
                        (if d < 0.8 { '●' } else { '█' }, 0.9)
                    } else if spoke {
                        ('▓', 0.8)
                    } else if d > g.r - 2.4 {
                        ('░', 0.35)
                    } else {
                        continue;
                    };
                    let col = self.brass.scale(light * k * 0.75).lerp(Rgb(255, 230, 170), if rim && light > 0.9 { 0.15 } else { 0.0 });
                    cv.tint(x, y, col.scale(0.5), begin * k * 0.7);
                    cv.puta(x, y, ch, col, begin * 0.75);
                }
            }
        }

        // the letters on their plates, slot by slot
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let s = g.slot as f32 / self.slots.max(1) as f32;
            let at = tm.enter * (0.3 + 0.55 * s);
            let k = ((t - at) / 0.7).clamp(0.0, 1.0);
            if k <= 0.0 {
                continue;
            }
            // overshoot and settle: the plate locks with a jolt
            let ease = 1.0 - (1.0 - k).powi(3) + (k * 9.0).sin() * (1.0 - k) * 0.12;
            let from = if g.slot % 2 == 0 { -1.0 } else { 1.0 } * rows as f32 * 0.6;
            let leave_at = 0.1 + 0.6 * s;
            let leave = smooth(leave_at, leave_at + 0.25, out);
            let off = from * (1.0 - ease) - from * ease_in(leave);
            let y = (g.y as f32 + off).round() as i32;
            let lock = (-(t - at - 0.7).max(0.0) * 3.0).exp() * (k >= 1.0) as i32 as f32;
            let col = f.lerp(Rgb(255, 240, 200), lock * 0.5);
            sc.put(cv, g, g.x, y, col, b, sc.a(i) * begin.max(0.3) * (1.0 - leave * 0.3));
        }
    }
}
