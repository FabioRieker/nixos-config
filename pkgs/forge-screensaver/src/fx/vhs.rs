//! VHS: an old tape on a CRT. Static first, then the picture rolls in
//! with the tracking bar, the colours split and the lines tear; slowly the
//! letters settle and hold, with a glitch now and then. At the end the set
//! is switched off: the picture folds into a line, then a dot.

use super::kit::label;
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const SNOW: &[char] = &['░', '▒', '▓', '·', ':', ' ', ' ', '.'];

struct Vhs {
    tm: Tm,
    glitches: Vec<(f32, f32)>,
    red: Rgb,
    cyan: Rgb,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x766873);
    let mut glitches = Vec::new();
    let mut t = tm.enter + rng.range(1.5, 3.0);
    while t < tm.hold - 0.5 {
        glitches.push((t, rng.range(0.15, 0.4)));
        t += rng.range(2.5, 5.0);
    }
    Box::new(Vhs { tm, glitches, red: Rgb(255, 50, 80).lerp(sc.pal.red, 0.3), cyan: Rgb(40, 220, 255).lerp(sc.pal.cyan, 0.3) })
}

impl Effect for Vhs {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols, sc.rows);
        // how unstable the picture is: static, then settling, plus glitches
        let snow = 1.0 - smooth(tm.enter * 0.1, tm.enter * 0.35, t);
        let settle = 1.0 - smooth(tm.enter * 0.2, tm.enter * 0.95, t);
        let mut glitch = 0.0f32;
        for &(g0, len) in &self.glitches {
            if t >= g0 && t < g0 + len {
                glitch = glitch.max(1.0 - (t - g0) / len);
            }
        }
        let unstable = (settle + glitch * 0.6).min(1.0);
        let off = smooth(0.0, 0.35, out);
        // the switch-off: the picture folds to a line, then a dot
        let fold = smooth(0.35, 0.6, out);
        let dot = smooth(0.6, 0.85, out);
        let cy = rows as f32 / 2.0;
        let half = (1.0 - fold) * cy + 0.5;
        let roll = (t * 9.0) % (rows as f32 + 12.0) - 6.0;

        // the screen: dark glass with scanlines and a faint vignette
        let glass = sc.pal.bg.lerp(Rgb(10, 12, 14), 0.5);
        for y in 0..rows {
            let scan = if y % 2 == 0 { 1.0 } else { 0.82 };
            for x in 0..cols {
                let (dx, dy) = (x as f32 / cols as f32 - 0.5, y as f32 / rows as f32 - 0.5);
                let vig = 1.0 - (dx * dx + dy * dy) * 0.9;
                if let Some(c) = cv.at(x, y) {
                    c.bg = sc.pal.bg.lerp(glass.scale(scan * vig), 1.0 - fold);
                }
            }
        }
        // static at the start (and inside the tracking bar)
        let bar = settle * 0.8 + glitch;
        for y in 0..rows {
            let in_bar = bar > 0.05 && (y as f32 - roll).abs() < 2.5 + bar * 3.0;
            let v = (snow + if in_bar { 0.6 * bar } else { 0.0 }).min(1.0);
            if v < 0.02 || (y as f32 - cy).abs() > half {
                continue;
            }
            for x in 0..cols {
                let n = hash(x, y, (t * 24.0) as u32);
                let ch = SNOW[(n % SNOW.len() as u32) as usize];
                if ch != ' ' {
                    let g = 80 + (n >> 8) % 140;
                    cv.puta(x, y, ch, Rgb(g as u8, g as u8, (g + 10).min(255) as u8), v * 0.7);
                }
            }
        }

        // the letters: torn lines, split colours, a rolling picture
        let show = smooth(tm.enter * 0.12, tm.enter * 0.4, t) * (1.0 - off * 0.2);
        let vroll = if settle > 0.0 { (settle * settle * (t * 0.9).sin() * rows as f32 * 0.25) as i32 } else { 0 };
        // two passes: the split colours first, the picture over them
        for pass in 0..2 {
            for (i, g) in sc.text.glyphs.iter().enumerate() {
                let (f, b) = sc.colors(g);
                let mut y = g.y + vroll;
                if y >= rows {
                    y -= rows;
                }
                if (y as f32 - cy).abs() > half {
                    continue;
                }
                // each scanline tears sideways by its own amount
                let tear = (noise(y as f32 * 0.4, t * 6.0, 81) - 0.5) * 2.0;
                let mut x = g.x + (tear * unstable * 7.0) as i32;
                if (y as f32 - roll).abs() < 2.0 && bar > 0.05 {
                    x += (bar * 6.0) as i32;
                }
                if fold > 0.0 {
                    y = (cy + (y as f32 - cy) * (1.0 - fold)).round() as i32;
                }
                let split = (unstable * 3.0).round() as i32;
                let a = sc.a(i) * show * (1.0 - dot);
                if pass == 0 {
                    if split > 0 {
                        cv.puta(x - split, y, g.ch, self.red, a * 0.8);
                        cv.puta(x + split, y, g.ch, self.cyan, a * 0.8);
                    }
                    // the phosphor's glow round the letters
                    for dx in [-2, -1, 1, 2] {
                        cv.tint(x + dx, y, f, a * 0.06);
                    }
                    continue;
                }
                let bright = f.lerp(Rgb(255, 255, 255), fold * 0.8 + 0.08 * (y % 2) as f32);
                sc.put(cv, g, x, y, bright, b.map(|b| b.scale(if y % 2 == 0 { 1.0 } else { 0.85 })), a);
            }
        }
        // the last dot of light
        if fold > 0.9 && dot < 1.0 {
            let (cx, cyi) = (cols / 2, rows / 2);
            let w = ((1.0 - dot) * cols as f32 * 0.4) as i32;
            for x in cx - w..=cx + w {
                let k = 1.0 - ((x - cx).abs() as f32 / (w.max(1)) as f32);
                cv.puta(x, cyi, '─', Rgb(240, 245, 255), k * (1.0 - dot));
            }
            cv.puta(cx, cyi, '●', Rgb(255, 255, 255), 1.0 - smooth(0.85, 1.0, out));
        }

        // the on-screen display of the deck
        let osd = Rgb(230, 235, 240).lerp(sc.pal.text, 0.3);
        let osd_a = smooth(tm.enter * 0.35, tm.enter * 0.5, t) * (1.0 - off) * (if (t * 1.2) % 2.0 < 1.6 || t > tm.enter { 1.0 } else { 0.3 });
        if osd_a > 0.02 && rows > 10 {
            let (mx, my) = ((cols / 28).max(2), (rows / 12).max(1));
            label(cv, mx, my, if t < tm.enter * 0.6 { "▶ PLAY   TRACKING" } else { "▶ PLAY" }, osd, osd_a);
            let s = (t * 1.0) as i32;
            let tc = format!("SP  0:{:02}:{:02}", s / 60, s % 60);
            label(cv, cols - mx - tc.chars().count() as i32, rows - my - 1, &tc, osd, osd_a);
        }
    }
}
