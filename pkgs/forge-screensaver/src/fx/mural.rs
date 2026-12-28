//! Mural: the current wallpaper redrawn in characters and its own colours,
//! revealed in the dark by a wandering spotlight that leaves a soft memory
//! of what it lit; the letters sit on top. At the end the light goes out.

use super::{glow_map, Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const RAMP: &[char] = &[' ', '.', '·', ':', ';', '+', '*', 'x', '%', '#', '▓', '█'];

struct Mural {
    tm: Tm,
    /// per cell: character, its colour, the background tint
    img: Vec<(char, Rgb, Rgb)>,
    seen: Vec<f32>,
    plate: Vec<f32>,
}

/// The wallpaper scaled to the grid, one colour per cell.
fn load(cols: i32, rows: i32) -> Option<Vec<Rgb>> {
    let path = std::env::var("FORGE_SCREENSAVER_WALL").ok().or_else(|| {
        let cache = std::env::var("XDG_CACHE_HOME").unwrap_or_else(|_| format!("{}/.cache", std::env::var("HOME").unwrap_or_default()));
        // wall.set.png is the still HyDE keeps for any wallpaper, video too
        ["wall.set.png", "wall.set"].iter().map(|f| format!("{cache}/hyde/{f}")).find(|p| std::path::Path::new(p).exists())
    })?;
    let out = std::process::Command::new("magick")
        .arg(format!("{path}[0]"))
        .args(["-resize", &format!("{cols}x{rows}!"), "-depth", "8", "rgb:-"])
        .stderr(std::process::Stdio::null())
        .output()
        .ok()?;
    let n = (cols * rows) as usize;
    if !out.status.success() || out.stdout.len() < n * 3 {
        return None;
    }
    Some(out.stdout.chunks(3).take(n).map(|c| Rgb(c[0], c[1], c[2])).collect())
}

/// Without a wallpaper: a painted dusk (hills under a gradient sky).
fn painted(sc: &Scene) -> Vec<Rgb> {
    let (cols, rows) = (sc.cols, sc.rows);
    let mut v = Vec::with_capacity((cols * rows) as usize);
    for y in 0..rows {
        for x in 0..cols {
            let (xf, yf) = (x as f32 / cols as f32, y as f32 / rows as f32);
            let sky = sc.pal.second.lerp(sc.pal.main, yf * 1.2);
            let hill = 0.62 + 0.1 * (xf * 7.0).sin() + 0.08 * fbm(xf * 6.0, 0.0, 3, 3);
            let c = if yf > hill { sc.pal.shade.lerp(sc.pal.bg, (yf - hill) * 2.0) } else { sky.lerp(sc.pal.bg, 0.2 + 0.3 * (1.0 - yf)) };
            v.push(c);
        }
    }
    v
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let img = load(sc.cols, sc.rows)
        .unwrap_or_else(|| painted(sc))
        .into_iter()
        .map(|c| {
            let l = (0.2126 * c.0 as f32 + 0.7152 * c.1 as f32 + 0.0722 * c.2 as f32) / 255.0;
            let ch = RAMP[((l.powf(0.8) * (RAMP.len() - 1) as f32).round() as usize).clamp(1, RAMP.len() - 1)];
            (ch, c.saturate(1.25).lerp(Rgb(255, 255, 255), 0.08), c.lerp(sc.pal.bg, 0.6))
        })
        .collect();
    let n = (sc.cols * sc.rows) as usize;
    let plate = glow_map(&sc.text, sc.cols, sc.rows, 4);
    Box::new(Mural { tm, img, seen: vec![0.0; n], plate })
}

impl Effect for Mural {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (cols, rows) = (sc.cols as f32, sc.rows as f32);
        // the spotlight wanders on a slow figure of eight
        let sx = cols * (0.5 + 0.38 * (t * 0.31).sin());
        let sy = rows * (0.5 + 0.32 * (t * 0.47 + 1.0).sin());
        let rad = rows * 0.36 * (0.4 + 0.6 * smooth(0.0, 2.0, t)) * (1.0 - smooth(0.2, 0.9, out));
        // the whole picture comes up through the entrance
        let base = 0.62 * smooth(tm.enter * 0.35, tm.enter, t) * (1.0 - smooth(0.0, 0.7, out));
        let memory = 1.0 - smooth(0.0, 0.6, out);
        for y in 0..sc.rows {
            for x in 0..sc.cols {
                let i = (y * sc.cols + x) as usize;
                let (dx, dy) = ((x as f32 - sx) * 0.5, y as f32 - sy);
                let d = (dx * dx + dy * dy).sqrt() / rad.max(0.1);
                let spot = (1.0 - d * d).max(0.0);
                let s = &mut self.seen[i];
                *s = (*s + spot * dt * 1.6).min(0.45);
                let lit = (base + spot * 0.75 + *s * memory).min(1.0);
                let (ch, col, tint) = self.img[i];
                // keep the plate behind the letters dark so they read
                let lit = (lit * (1.0 - self.plate[i] * 0.75) * 24.0).round() / 24.0;
                if lit < 0.03 {
                    continue;
                }
                cv.tint(x, y, tint, lit * 0.35);
                cv.puta(x, y, ch, col, lit);
            }
        }
        let ta = smooth(tm.enter * 0.5, tm.enter, t) * (1.0 - smooth(0.1, 0.6, out));
        sc.draw_text(cv, ta, &|_, _, c| c);
    }
}
