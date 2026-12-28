//! Constelación: the night sky fills with stars; bright stars light up along
//! the letters and thin lines join them one by one until the letters are
//! drawn, then they fill with a faint glow. A shooting star now and then.
//! At the end the lines let go and the stars drift apart.

use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

struct Node {
    x: f32,
    y: f32,
    t: f32,
    /// index of the node it links to (the next one on the stroke)
    next: Option<usize>,
    dx: f32,
    dy: f32,
}

struct Constelacion {
    tm: Tm,
    stars: Vec<(i32, i32, f32, f32)>,
    nodes: Vec<Node>,
    shooting: Option<(f32, f32, f32, f32)>,
    rng: Rng,
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mut rng = Rng::new(sc.seed ^ 0x636f6e);
    let stars = (0..(sc.cols * sc.rows / 30).clamp(60, 1200))
        .map(|_| (rng.below(sc.cols as usize) as i32, rng.below(sc.rows as usize) as i32, rng.range(0.15, 1.0), rng.range(0.0, 6.28)))
        .collect();
    // nodes every few cells along each stroke
    let mut strokes: Vec<&Vec<(f32, f32)>> = sc.text.strokes.iter().collect();
    strokes.sort_by(|a, b| a[0].0.partial_cmp(&b[0].0).unwrap_or(std::cmp::Ordering::Equal));
    let spacing = (sc.text.height() as f32 * 0.55).clamp(3.0, 9.0);
    let mut nodes: Vec<Node> = Vec::new();
    for s in &strokes {
        let mut pts = vec![s[0]];
        let mut acc = 0.0;
        for w in s.windows(2) {
            let d = ((w[1].0 - w[0].0).powi(2) + ((w[1].1 - w[0].1) * 2.0).powi(2)).sqrt();
            acc += d;
            if acc >= spacing {
                pts.push(w[1]);
                acc = 0.0;
            }
        }
        let last = *s.last().unwrap();
        if pts.last() != Some(&last) {
            if acc < spacing * 0.4 && pts.len() > 1 {
                pts.pop();
            }
            pts.push(last);
        }
        let base = nodes.len();
        for (k, p) in pts.iter().enumerate() {
            nodes.push(Node {
                x: p.0,
                y: p.1,
                t: 0.0,
                next: if k + 1 < pts.len() { Some(base + k + 1) } else { None },
                dx: rng.range(-1.0, 1.0),
                dy: rng.range(-1.0, 1.0),
            });
        }
    }
    let n = nodes.len().max(1) as f32;
    for (k, nd) in nodes.iter_mut().enumerate() {
        nd.t = tm.enter * (0.22 + 0.55 * k as f32 / n);
    }
    Box::new(Constelacion { tm, stars, nodes, shooting: None, rng })
}

impl Effect for Constelacion {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let sky = sc.pal.bg.lerp(Rgb(8, 14, 34), 0.5);
        for c in cv.cells.iter_mut() {
            c.bg = sky;
        }
        let star_col = sc.pal.text.lerp(sc.pal.blue, 0.25);
        for (k, &(x, y, b, ph)) in self.stars.iter().enumerate() {
            let appear = smooth(0.0, tm.enter * 0.35, t - (k % 17) as f32 * 0.08);
            let v = b * (0.6 + 0.4 * (t * (0.6 + b) + ph).sin()) * appear * (1.0 - smooth(0.5, 1.0, out));
            let ch = if v > 0.8 { '+' } else if v > 0.45 { '·' } else { '.' };
            cv.puta(x, y, ch, star_col, v);
        }

        // faint fill of the letters once the lines are done
        let fill = smooth(tm.enter * 0.8, tm.enter + 1.5, t) * (1.0 - smooth(0.0, 0.5, out));
        sc.draw_text(cv, fill * 0.75, &|_, _, c| c.lerp(sky, 0.2));

        // lines between nodes
        let line_col = sc.pal.second.lerp(sc.pal.text, 0.55);
        let text = &sc.text;
        for nd in &self.nodes {
            let Some(nx) = nd.next else { continue };
            let other = &self.nodes[nx];
            let mut k = ((t - other.t) / 0.25).clamp(0.0, 1.0);
            if out > 0.0 {
                k *= 1.0 - smooth(0.0, 0.4, out - (nd.t / tm.enter) * 0.2);
            }
            if k <= 0.0 {
                continue;
            }
            let drift = smooth(0.2, 1.0, out) * 6.0;
            let a = (nd.x + nd.dx * drift, nd.y + nd.dy * drift * 0.5);
            let b = (other.x + other.dx * drift, other.y + other.dy * drift * 0.5);
            cv.line(a, b, k, line_col, 0.95 * (1.0 - fill * 0.4), &|x, y| !text.is_glyph(x, y) || fill < 0.3);
        }
        // the bright stars on the letters
        let bright = sc.pal.main.lerp(Rgb(255, 255, 255), 0.55);
        for nd in &self.nodes {
            let k = (t - nd.t) / 0.3;
            if k <= 0.0 {
                continue;
            }
            let drift = smooth(0.2, 1.0, out) * 6.0;
            let (x, y) = ((nd.x + nd.dx * drift).round() as i32, (nd.y + nd.dy * drift * 0.5).round() as i32);
            let flash = (1.0 - (k - 1.0).max(0.0) * 0.8).clamp(0.55, 1.0);
            let tw = 0.85 + 0.15 * (t * 2.3 + nd.x).sin();
            cv.puta(x, y, if k < 1.0 { '◆' } else { '*' }, bright, clamp01(k) * flash * tw * (1.0 - smooth(0.6, 1.0, out)));
        }

        // a shooting star once in a while
        if self.shooting.is_none() && t > tm.enter && t < tm.hold && self.rng.chance(0.006) {
            self.shooting = Some((self.rng.range(0.0, sc.cols as f32 * 0.7), self.rng.range(0.0, sc.rows as f32 * 0.3), t, self.rng.range(0.25, 0.5)));
        }
        if let Some((sx, sy, t0, slope)) = self.shooting {
            let k = (t - t0) / 0.9;
            if k > 1.0 {
                self.shooting = None;
            } else {
                for j in 0..14 {
                    let p = k * 60.0 - j as f32;
                    if p < 0.0 {
                        continue;
                    }
                    let (x, y) = (sx + p, sy + p * slope * 0.5);
                    cv.puta(x as i32, y as i32, if j == 0 { '*' } else { '─' }, star_col, (1.0 - j as f32 / 14.0) * (1.0 - k));
                }
            }
        }
    }
}
