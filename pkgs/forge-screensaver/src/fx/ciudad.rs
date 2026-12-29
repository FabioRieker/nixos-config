//! Ciudad: a city skyline at nightfall. Windows come on one by one across
//! the towers, red lights blink on the masts, and the windows behind the
//! letters light up floor by floor until the word glows across the
//! facades. In the hold searchlights sweep the clouds and traffic streams
//! along the street. At the end the city goes to sleep, floor by floor.

use super::kit::gh;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Ciudad {
    tm: Tm,
    /// roof height of each column, and which building it belongs to
    roof: Vec<i32>,
    bld: Vec<u16>,
    masts: Vec<(i32, i32)>,
    warm: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x63697479);
    let (cols, rows) = (sc.cols, sc.rows);
    let mut roof = vec![rows; cols.max(0) as usize];
    let mut bld = vec![0u16; cols.max(0) as usize];
    let mut masts = Vec::new();
    let mut x = 0;
    let mut id = 1u16;
    while x < cols {
        let w = rng.range(6.0, 18.0) as i32;
        let over_text = x + w > sc.text.x0 - 2 && x < sc.text.x1 + 2;
        // towers behind the lettering always rise above it
        let top = if over_text { (sc.text.y0 - 2 - rng.below(8) as i32).max(1) } else { (rows as f32 * rng.range(0.35, 0.8)) as i32 };
        for c in x..(x + w).min(cols) {
            roof[c as usize] = top;
            bld[c as usize] = id;
        }
        if rng.chance(0.35) {
            masts.push((x + w / 2, top));
        }
        x += w + if rng.chance(0.3) { 1 } else { 0 };
        id += 1;
    }
    let warm = Rgb(255, 205, 120).lerp(sc.pal.yellow, 0.2);
    Box::new(Ciudad { tm, roof, bld, masts, warm })
}

impl Effect for Ciudad {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let begin = smooth(0.0, 1.5, t) * (1.0 - smooth(0.9, 1.0, out));
        let dusk = smooth(0.0, tm.enter * 0.6, t);
        let top = Rgb(60, 50, 90).lerp(Rgb(8, 10, 24), dusk);
        let low = Rgb(200, 110, 90).lerp(Rgb(30, 24, 48), dusk).lerp(sc.pal.bg, 0.2);
        super::kit::sky(sc, cv, top, low, begin);
        let street = rows - 2;

        // searchlights in the hold, sweeping over the sky
        let beams = smooth(tm.enter, tm.enter + 2.0, t) * (1.0 - smooth(0.0, 0.3, out));
        if beams > 0.0 {
            for k in 0..2 {
                let bx = cols as f32 * (0.25 + 0.5 * k as f32);
                let ang = -1.5708 + (t * 0.35 + k as f32 * 2.0).sin() * 0.6;
                for s in 0..rows * 3 {
                    let d = s as f32;
                    let (x, y) = (bx + ang.cos() * d * 2.0, street as f32 + ang.sin() * d);
                    if y < 0.0 {
                        break;
                    }
                    let w = 1.0 + d * 0.08;
                    for o in -(w as i32)..=(w as i32) {
                        cv.tint((x + o as f32 * 2.0 * -ang.sin()).round() as i32, (y + o as f32 * ang.cos()).round() as i32, Rgb(200, 210, 255), beams * 0.08 * (1.0 - d / (rows * 3) as f32));
                    }
                }
            }
        }

        // the towers and their windows
        for x in 0..cols {
            let r = self.roof[x as usize];
            let id = self.bld[x as usize] as i32;
            let shade = 0.8 + 0.2 * hf(id, 0, 521);
            for y in r..street {
                cv.tint(x, y, Rgb(14, 14, 24).scale(shade), begin);
                if sc.text.is_glyph(x, y) {
                    continue;
                }
                // a grid of windows, each with its own hour to switch on and off
                let win = (x - id) % 3 != 0 && (y - r) % 2 == 1;
                if !win {
                    continue;
                }
                let h = hf(x / 3 * 3, y, 522 + id as u32);
                let on_at = tm.enter * (0.15 + 0.7 * h);
                let off = smooth(0.15 + (1.0 - (y - r) as f32 / rows as f32) * 0.5, 0.25 + (1.0 - (y - r) as f32 / rows as f32) * 0.5, out);
                if h < 0.55 && t > on_at {
                    let flick = 0.8 + 0.2 * noise(x as f32, t * 0.3, 523);
                    let col = if hf(x, y, 524) > 0.8 { Rgb(170, 200, 255) } else { self.warm };
                    cv.puta(x, y, '▪', col.scale(flick), begin * 0.55 * (1.0 - off));
                } else {
                    cv.puta(x, y, '▪', Rgb(30, 32, 44), begin * 0.6);
                }
            }
            // rooftop edge
            if r < street {
                cv.puta(x, r, '▁', Rgb(60, 60, 80), begin * 0.8);
            }
        }
        for &(x, r) in &self.masts {
            for k in 1..4 {
                cv.puta(x, r - k, '│', Rgb(50, 50, 64), begin);
            }
            let blink = ((t * 1.2 + x as f32 * 0.37).fract() < 0.2) as i32 as f32;
            cv.tint(x, r - 4, Rgb(255, 60, 50), blink * 0.5 * begin);
            cv.puta(x, r - 4, '•', Rgb(255, 70, 60), (0.25 + 0.75 * blink) * begin);
        }

        // the street: headlights one way, tail lights the other
        for x in 0..cols {
            cv.tint(x, street, Rgb(24, 22, 30), begin);
            cv.tint(x, street + 1, Rgb(18, 16, 22), begin);
        }
        let traffic = smooth(tm.enter * 0.4, tm.enter, t) * (1.0 - smooth(0.4, 0.8, out));
        for k in 0..(cols / 14).max(4) {
            let sp = 18.0 + hf(k, 1, 525) * 14.0;
            let ox = hf(k, 2, 526) * cols as f32 * 3.0;
            let (x, y, col) = if k % 2 == 0 {
                (((t * sp + ox) % (cols as f32 + 20.0)) - 10.0, street, Rgb(255, 245, 210))
            } else {
                (cols as f32 + 10.0 - ((t * sp + ox) % (cols as f32 + 20.0)), street + 1, Rgb(255, 60, 50))
            };
            for d in 0..4 {
                let tail = if k % 2 == 0 { x - d as f32 } else { x + d as f32 };
                cv.puta(tail.round() as i32, y, '─', col, traffic * begin * (1.0 - d as f32 / 4.0));
            }
        }

        // the letters: lit windows, floor by floor from the street up
        let span = (sc.text.y1 - sc.text.y0).max(1) as f32;
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let floor = 1.0 - (g.y - sc.text.y0) as f32 / span;
            let at = tm.enter * (0.45 + 0.4 * floor) + gh(g, 527) * 0.4;
            let k = smooth(at, at + 0.3, t);
            if k <= 0.0 {
                continue;
            }
            let off_at = 0.45 + (1.0 - floor) * 0.35;
            let off = smooth(off_at, off_at + 0.08, out);
            let col = f.lerp(self.warm, 0.35).lerp(Rgb(255, 250, 235), (-(t - at).max(0.0) * 3.0).exp() * 0.5);
            cv.tint(g.x, g.y, self.warm, 0.12 * k * (1.0 - off));
            sc.put(cv, g, g.x, g.y, col, b, sc.a(i) * k * (1.0 - off) * begin);
        }
    }
}
