//! Vidriera: a gothic window. The stone frame and the lead lines draw
//! themselves, then the coloured panes are set one by one around the
//! letters, which are the last and brightest glass. Sunlight crosses the
//! window and throws its colours on the floor; at dusk it all goes dark.

use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const NONE: u16 = u16::MAX;
const LEAD: u16 = u16::MAX - 1;
const STONE: u16 = u16::MAX - 2;

struct Vidriera {
    tm: Tm,
    cell: Vec<u16>,
    panes: Vec<(Rgb, f32)>,
    bottom: i32,
    x0: i32,
    x1: i32,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x76696472);
    let (cols, rows) = (sc.cols, sc.rows);
    let mx = (sc.text.width() / 12).clamp(3, 16);
    let my = (sc.text.height() / 4).clamp(1, 4);
    let x0 = (sc.text.x0 - mx).max(1);
    let x1 = (sc.text.x1 + mx).min(cols - 2);
    let spring = (sc.text.y0 - my).max(2);
    let bottom = (sc.text.y1 + my).min(rows - 2);
    let arch_h = ((spring - 1) as f32).min(rows as f32 * 0.32).max(1.0);
    let cx = (x0 + x1) as f32 / 2.0;
    let hw = (x1 - x0) as f32 / 2.0;
    // an equilateral pointed arch over the window
    let top_at = |x: f32| -> f32 {
        let u = ((x - cx) / hw).abs().min(1.0);
        spring as f32 - arch_h * (4.0 - (u + 1.0).powi(2)).max(0.0).sqrt() / 3f32.sqrt()
    };
    // pane seeds on a jittered grid, closer together near the letters
    let mut seeds = Vec::new();
    let (sx, sy) = (9.0, 4.0);
    let mut y = spring as f32 - arch_h;
    while y < bottom as f32 + sy {
        let mut x = x0 as f32;
        while x < x1 as f32 + sx {
            seeds.push((x + rng.range(-0.4, 0.4) * sx, y + rng.range(-0.4, 0.4) * sy));
            x += sx;
        }
        y += sy;
    }
    let colors = [sc.pal.main, sc.pal.second, sc.pal.magenta, sc.pal.cyan, sc.pal.blue, sc.pal.red, sc.pal.yellow, sc.pal.green];
    let panes = seeds.iter().map(|_| (colors[rng.below(colors.len())].saturate(1.4), rng.f())).collect();
    let mut cell = vec![NONE; (cols * rows).max(0) as usize];
    // three lancets: two mullions split the body of the window
    let mull = [x0 as f32 + (x1 - x0) as f32 / 3.0, x0 as f32 + (x1 - x0) as f32 * 2.0 / 3.0];
    for y in 0..rows {
        for x in 0..cols {
            let (xf, yf) = (x as f32, y as f32);
            if x < x0 - 1 || x > x1 + 1 || y > bottom + 1 || yf < top_at(xf) - 1.0 {
                continue;
            }
            let inside = x >= x0 && x <= x1 && y <= bottom && yf >= top_at(xf);
            let i = (y * cols + x) as usize;
            if !inside {
                cell[i] = STONE;
                continue;
            }
            if y > spring && mull.iter().any(|m| (xf - m).abs() < 0.6) && !sc.text.is_glyph(x, y) {
                cell[i] = STONE;
                continue;
            }
            // the two nearest seeds: the lead runs where they are equally near
            let (mut d1, mut d2, mut k1) = (f32::MAX, f32::MAX, 0);
            for (k, s) in seeds.iter().enumerate() {
                let d = ((xf - s.0) * 0.5).powi(2) + (yf - s.1).powi(2);
                if d < d1 {
                    d2 = d1;
                    d1 = d;
                    k1 = k;
                } else if d < d2 {
                    d2 = d;
                }
            }
            cell[i] = if d2.sqrt() - d1.sqrt() < 0.45 && !sc.text.is_glyph(x, y) { LEAD } else { k1 as u16 };
        }
    }
    Box::new(Vidriera { tm, cell, panes, bottom, x0, x1 })
}

impl Effect for Vidriera {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        let frame_k = smooth(0.0, tm.enter * 0.25, t) * (1.0 - smooth(0.8, 1.0, out));
        let day = smooth(tm.enter * 0.6, tm.enter, t) * (1.0 - smooth(0.0, 0.7, out));
        let stone = sc.pal.bg.lerp(Rgb(70, 66, 72), 0.7);
        let lead = sc.pal.bg.lerp(Rgb(8, 8, 10), 0.6);
        // the sun: a slanted band sweeping slowly across the window
        let sun_x = lerp(self.x0 as f32 - 30.0, self.x1 as f32 + 30.0, smooth(tm.enter * 0.5, tm.len, t));
        let interior = sc.pal.bg.lerp(Rgb(6, 6, 10), 0.4);
        for y in 0..rows {
            for x in 0..cols {
                if let Some(c) = cv.at(x, y) {
                    c.bg = sc.pal.bg.lerp(interior, frame_k);
                }
            }
        }
        for y in 0..rows {
            for x in 0..cols {
                let id = self.cell[(y * cols + x) as usize];
                match id {
                    NONE => {}
                    STONE => {
                        // the frame is built from the bottom up
                        let k = smooth(0.0, 0.25, frame_k - (1.0 - y as f32 / rows as f32) * 0.6 + 0.15);
                        cv.tint(x, y, stone, k * 0.9);
                        if hf(x, y, 131) > 0.8 {
                            cv.puta(x, y, '░', stone.lerp(Rgb(150, 145, 150), 0.4), k * 0.5);
                        }
                    }
                    LEAD => {
                        let k = smooth(0.0, 0.2, frame_k - hf(x, y, 132) * 0.5);
                        cv.tint(x, y, lead, k);
                    }
                    p => {
                        let (col, order) = self.panes[p as usize];
                        let glyph = sc.text.is_glyph(x, y);
                        let at = if glyph { tm.enter * (0.75 + order * 0.15) } else { tm.enter * (0.25 + order * 0.5) };
                        let set = smooth(at, at + 0.4, t);
                        if set <= 0.0 {
                            continue;
                        }
                        let flash = (-(t - at - 0.4).max(0.0) * 4.0).exp() * set;
                        let beam = (1.0 - ((x as f32 + (y as f32) * 2.2) - sun_x).abs() / 26.0).max(0.0);
                        let light = 0.22 + 0.45 * day + beam * 0.35 * day;
                        let tex = 0.85 + 0.15 * noise(x as f32 * 0.5, y as f32 * 0.9, 133);
                        if glyph {
                            continue;
                        }
                        // a lead outline round the letters keeps them legible
                        let edge = [(-1, 0), (1, 0), (0, -1), (0, 1), (-2, 0), (2, 0)].iter().any(|&(dx, dy)| sc.text.is_glyph(x + dx, y + dy));
                        if edge {
                            cv.tint(x, y, lead, set);
                            continue;
                        }
                        // the glass behind the lettering is darker
                        let behind = if y >= sc.text.y0 - 1 && y <= sc.text.y1 + 1 && x >= sc.text.x0 - 2 && x <= sc.text.x1 + 2 { 0.6 } else { 1.0 };
                        cv.tint(x, y, col.scale(tex * behind), (light * set + flash * 0.3).min(0.72) * (1.0 - smooth(0.6, 1.0, out)));
                        if hf(x, y, 134) > 0.93 {
                            cv.puta(x, y, '·', col.lerp(Rgb(255, 255, 255), 0.6), light * set * 0.6);
                        }
                    }
                }
            }
        }
        // the letters: the clearest glass, in their own colours
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let (f, b) = sc.colors(g);
            let order = hf(g.x / 3, g.y / 2, 135);
            let at = tm.enter * (0.75 + order * 0.15);
            let set = smooth(at, at + 0.4, t);
            let beam = (1.0 - ((g.x as f32 + g.y as f32 * 2.2) - sun_x).abs() / 26.0).max(0.0);
            let glow = 0.25 + 0.5 * day + beam * 0.45 * day;
            let flash = (-(t - at - 0.4).max(0.0) * 4.0).exp() * set;
            let a = sc.a(i) * set * (1.0 - smooth(0.6, 1.0, out)).max(0.0);
            cv.tint(g.x, g.y, f.scale(0.5), a * glow * 0.6);
            sc.put(cv, g, g.x, g.y, f.lerp(Rgb(255, 250, 235), (beam * 0.35 * day + flash * 0.5).min(0.7)).scale(0.6 + 0.4 * glow.min(1.0)), b, a);
        }
        // the colours thrown on the floor below the window
        if day > 0.01 {
            for y in (self.bottom + 2)..rows {
                let dy = (y - self.bottom) as f32;
                for x in 0..cols {
                    let sx = x - (dy * 1.6) as i32;
                    let sy = self.bottom - (dy * 0.8) as i32;
                    if sx < 0 || sx >= cols || sy < 0 {
                        continue;
                    }
                    let id = self.cell[(sy * cols + sx) as usize];
                    if (id as usize) < self.panes.len() {
                        let beam = (1.0 - ((sx as f32 + sy as f32 * 2.2) - sun_x).abs() / 26.0).max(0.0);
                        cv.tint(x, y, self.panes[id as usize].0, day * (0.08 + beam * 0.22) * (1.0 - dy / (rows - self.bottom) as f32));
                    }
                }
            }
        }
    }
}
