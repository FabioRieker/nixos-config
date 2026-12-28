//! Marea: the sea covers everything; the tide goes out and leaves the
//! letters written in foam on the wet sand; small waves lap at the shore;
//! at the end the tide comes back in and washes them away.

use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Marea {
    tm: Tm,
    /// per cell: when the water last left it (for the wet sheen)
    dried: Vec<f32>,
    /// per glyph: has the tide uncovered it yet / washed it off
    shown: Vec<bool>,
    washed: Vec<bool>,
    deep: Rgb,
    shallow: Rgb,
    sand: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let n = sc.text.glyphs.len();
    Box::new(Marea {
        tm,
        dried: vec![-100.0; (sc.cols * sc.rows) as usize],
        shown: vec![false; n],
        washed: vec![false; n],
        deep: sc.pal.blue.lerp(Rgb(6, 30, 60), 0.6),
        shallow: sc.pal.cyan.lerp(sc.pal.blue, 0.3),
        sand: sc.pal.main.lerp(Rgb(120, 100, 75), 0.6).lerp(sc.pal.bg, 0.72),
    })
}

impl Marea {
    /// Water line (rows from the top) at column x: below it is sea.
    fn line(&self, sc: &Scene, x: f32, t: f32) -> f32 {
        let tm = self.tm;
        let rows = sc.rows as f32;
        let shore = rows * 0.86;
        let level = if t < tm.enter {
            lerp(-4.0, shore, ease_io(t / tm.enter))
        } else if t < tm.hold {
            shore + 1.2 * ((t - tm.enter) * 0.9).sin()
        } else {
            lerp(shore, -6.0, ease_in(tm.p_out(t)) * 0.7 + tm.p_out(t) * 0.3)
        };
        level + 1.4 * (x * 0.07 + t * 1.1).sin() + 0.8 * (x * 0.19 - t * 1.9).sin() + 1.6 * (fbm(x * 0.04, t * 0.25, 7, 2) - 0.5)
    }
}

impl Effect for Marea {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let a_all = smooth(0.0, 1.5, t);
        let foam = Rgb(235, 245, 250).lerp(sc.pal.text, 0.3);
        let lines: Vec<f32> = (0..sc.cols).map(|x| self.line(sc, x as f32, t)).collect();
        for x in 0..sc.cols {
            let wl = lines[x as usize];
            for y in 0..sc.rows {
                let i = (y * sc.cols + x) as usize;
                let d = y as f32 - wl;
                if d >= 0.0 {
                    self.dried[i] = t;
                    // the sea: deeper further from the line, moving ripples
                    let depth = (d / 14.0).min(1.0);
                    let bgc = self.shallow.lerp(self.deep, depth).lerp(sc.pal.bg, 0.55);
                    cv.tint(x, y, bgc, a_all);
                    let n = noise(x as f32 * 0.18 - t * 0.6, y as f32 * 0.5 + t * 0.3, 5);
                    let ch = if d < 0.9 {
                        if n > 0.5 { '▒' } else { '░' }
                    } else if n > 0.72 {
                        '~'
                    } else if n > 0.62 {
                        '-'
                    } else if n < 0.2 {
                        '·'
                    } else {
                        ' '
                    };
                    let col = if d < 0.9 { foam } else { self.shallow.lerp(foam, 0.25 * (1.0 - depth)) };
                    if ch != ' ' {
                        cv.puta(x, y, ch, col, a_all * if d < 0.9 { 0.85 } else { 0.5 });
                    }
                    if d < 2.5 && d >= 0.9 && n > 0.45 {
                        cv.puta(x, y, '°', foam, a_all * 0.5);
                    }
                } else {
                    // sand, darker while still wet
                    let wet = (1.0 - (t - self.dried[i]) / 6.0).clamp(0.0, 1.0);
                    let col = self.sand.lerp(self.deep.lerp(sc.pal.bg, 0.6), wet * 0.5);
                    cv.tint(x, y, col, a_all * 0.55);
                    if hash(x, y, 3) % 23 == 0 {
                        cv.puta(x, y, '.', self.sand.scale(1.8), a_all * 0.5);
                    }
                }
            }
        }
        // the foam letters: they appear once the water has left them and
        // go when it returns
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            let wl = lines[(g.x.clamp(0, sc.cols - 1)) as usize];
            let under = g.y as f32 >= wl;
            if i < self.shown.len() {
                if !under && t < tm.hold {
                    self.shown[i] = true;
                }
                if under && t >= tm.hold && self.shown[i] {
                    self.washed[i] = true;
                }
                if !self.shown[i] || self.washed[i] {
                    continue;
                }
            } else if under {
                continue;
            }
            let (f, _) = sc.colors(g);
            let col = foam.lerp(f, 0.35);
            let bub = hf(g.x, g.y, (t * 1.5) as u32 + i as u32 % 3);
            let ch = if !g.small && bub > 0.975 { if bub > 0.99 { '°' } else { '◦' } } else { g.ch };
            let fresh = (1.0 - (t - self.dried[(g.y * sc.cols + g.x).clamp(0, sc.cols * sc.rows - 1) as usize]) / 1.5).clamp(0.0, 1.0);
            cv.puta(g.x, g.y, ch, col.lerp(Rgb(255, 255, 255), fresh * 0.5), sc.a(i) * a_all);
            if g.bg == crate::font::Role::Shade {
                cv.tint(g.x, g.y, self.shallow.lerp(sc.pal.bg, 0.4), 0.6 * sc.a(i));
            }
        }
    }
}
