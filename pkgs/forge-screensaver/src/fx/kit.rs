//! Small tools the later scenes share.

use super::Scene;
use crate::canvas::Canvas;
use crate::font::{Glyph, Text};
use crate::util::*;

/// A steady random number for a glyph cell (the same every frame, and the
/// same for the same cell after the clock changes a digit).
pub fn gh(g: &Glyph, s: u32) -> f32 {
    hf(g.x, g.y, s)
}

/// Write a short line of text.
pub fn label(cv: &mut Canvas, x: i32, y: i32, s: &str, col: Rgb, a: f32) {
    for (k, ch) in s.chars().enumerate() {
        if ch != ' ' {
            cv.puta(x + k as i32, y, ch, col, a);
        }
    }
}

/// The pen's path through the strokes in reading order, timed from t0 over
/// `span` seconds, and for each glyph the moment the pen passes it.
pub fn pen_path(text: &Text, t0: f32, span: f32, lift: f32) -> (Vec<(f32, f32, f32)>, Vec<f32>) {
    let mut strokes: Vec<&Vec<(f32, f32)>> = text.strokes.iter().filter(|s| !s.is_empty()).collect();
    strokes.sort_by(|a, b| a[0].0.partial_cmp(&b[0].0).unwrap_or(std::cmp::Ordering::Equal));
    let seg = |w: &[(f32, f32)]| ((w[1].0 - w[0].0).powi(2) + ((w[1].1 - w[0].1) * 2.0).powi(2)).sqrt();
    let total: f32 = strokes.iter().map(|s| s.windows(2).map(seg).sum::<f32>() + lift).sum::<f32>().max(1.0);
    let mut path = Vec::new();
    let mut acc = 0.0;
    for s in strokes {
        acc += lift;
        if s.len() == 1 {
            path.push((s[0].0, s[0].1, t0 + span * acc / total));
        }
        for w in s.windows(2) {
            let d = seg(w);
            let n = (d / 0.7).ceil().max(1.0) as i32;
            for k in 0..n {
                let f = k as f32 / n as f32;
                path.push((w[0].0 + (w[1].0 - w[0].0) * f, w[0].1 + (w[1].1 - w[0].1) * f, t0 + span * (acc + d * f) / total));
            }
            acc += d;
        }
    }
    let reveal = text
        .glyphs
        .iter()
        .map(|g| {
            if g.small || path.is_empty() {
                return t0 + span * (0.9 + g.gx * 0.1);
            }
            let mut best = (f32::MAX, t0);
            for &(x, y, t) in &path {
                let d = (x - g.x as f32 - 0.5).powi(2) + ((y - g.y as f32 - 0.5) * 2.0).powi(2);
                if d < best.0 {
                    best = (d, t);
                }
            }
            best.1 + best.0.sqrt() * 0.03
        })
        .collect();
    (path, reveal)
}

/// Where the pen is at time t (None before it starts or after it ends).
pub fn pen_at(path: &[(f32, f32, f32)], t: f32) -> Option<(f32, f32)> {
    if path.is_empty() || t < path[0].2 || t > path[path.len() - 1].2 {
        return None;
    }
    let k = path.partition_point(|p| p.2 < t).min(path.len() - 1);
    Some((path[k].0, path[k].1))
}

/// A point on an ellipse (rx across, ry down) around (cx, cy).
pub fn ell(cx: f32, cy: f32, rx: f32, ry: f32, ang: f32) -> (f32, f32) {
    (cx + ang.cos() * rx, cy + ang.sin() * ry)
}

/// Draw a dotted or lined ellipse arc from a0 over `sweep` radians.
pub fn arc(cv: &mut Canvas, c: (f32, f32), r: (f32, f32), a0: f32, sweep: f32, ch: Option<char>, col: Rgb, a: f32) {
    let steps = ((r.0 + r.1) * sweep.abs() * 1.2) as i32 + 4;
    for k in 0..=steps {
        let ang = a0 + sweep * k as f32 / steps as f32;
        let (x, y) = ell(c.0, c.1, r.0, r.1, ang);
        // the tangent decides the line character
        let (dx, dy) = (-ang.sin() * r.0, ang.cos() * r.1);
        let chr = ch.unwrap_or_else(|| slope_char(dx, dy * 2.0));
        cv.puta(x.round() as i32, y.round() as i32, chr, col, a);
    }
}

/// The sky behind a night scene: the wallpaper's background pulled toward
/// a deep colour, darker at the top.
pub fn sky(sc: &Scene, cv: &mut Canvas, top: Rgb, low: Rgb, k: f32) {
    if k <= 0.0 {
        return;
    }
    let rows = sc.rows.max(1) as f32;
    for y in 0..sc.rows {
        let c = sc.pal.bg.lerp(top.lerp(low, y as f32 / rows), k);
        for x in 0..sc.cols {
            if let Some(cell) = cv.at(x, y) {
                cell.bg = c;
            }
        }
    }
}

/// Draw a glyph cell with another character (a petal, a flake) in its place.
pub fn put_as(cv: &mut Canvas, g: &Glyph, x: i32, y: i32, ch: char, fg: Rgb, bg: Option<Rgb>, a: f32) {
    if a <= 0.02 {
        return;
    }
    if let Some(b) = bg {
        if ch == g.ch {
            cv.tint(x, y, b, a);
        }
    }
    cv.puta(x, y, ch, fg, a);
}

/// A block character turned upside down (for reflections).
pub fn flip_v(ch: char) -> char {
    match ch {
        '▀' => '▄',
        '▄' => '▀',
        '▘' => '▖',
        '▖' => '▘',
        '▝' => '▗',
        '▗' => '▝',
        '▛' => '▙',
        '▙' => '▛',
        '▜' => '▟',
        '▟' => '▜',
        '╭' => '╰',
        '╰' => '╭',
        '╮' => '╯',
        '╯' => '╮',
        '/' => '\\',
        '\\' => '/',
        c => c,
    }
}
