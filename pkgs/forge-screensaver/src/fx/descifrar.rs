//! Descifrar: a framed panel full of changing symbols. A scanning beam
//! sweeps it again and again, and on each pass more cells lock: the ones
//! inside the letters become the letters, the rest fall silent. Now and
//! then a cell slips and is locked again; at the end it all scrambles and
//! the panel shuts.

use super::kit::{gh, label};
use super::{Effect, Scene, Tm};
use crate::canvas::Canvas;
use crate::util::*;

const SYM: &[char] = &[
    'A', 'B', 'C', 'D', 'E', 'F', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '#', '%', '&', '+', '=', '<', '>', '/', '\\', 'Σ', 'Δ', 'Ξ', 'Ψ', 'Ω', 'λ', 'π', 'ж', 'ф', '¤', '§', '¦', '¥', '∆', '≠', '≈', '÷',
];

struct Descifrar {
    tm: Tm,
    box_: (i32, i32, i32, i32),
}

pub fn new(sc: &Scene, tm: Tm) -> Box<dyn Effect> {
    let mx = (sc.text.width() / 10).clamp(3, 14);
    let my = (sc.text.height() / 5).clamp(1, 4);
    let x0 = (sc.text.x0 - mx).max(1);
    let x1 = (sc.text.x1 + mx).min(sc.cols - 2);
    let y0 = (sc.text.y0 - my).max(2);
    let y1 = (sc.text.y1 + my).min(sc.rows - 3);
    Box::new(Descifrar { tm, box_: (x0, y0, x1, y1) })
}

impl Effect for Descifrar {
    fn draw(&mut self, sc: &Scene, t: f32, _dt: f32, cv: &mut Canvas) {
        let tm = self.tm;
        let out = tm.p_out(t);
        let (x0, y0, x1, y1) = self.box_;
        let (w, _h) = ((x1 - x0).max(1) as f32, (y1 - y0).max(1) as f32);
        // the frame opens from its centre line
        let open = smooth(0.0, 1.0, t) * (1.0 - smooth(0.75, 1.0, out));
        let cy = (y0 + y1) as f32 / 2.0;
        let hy = (y1 - y0) as f32 / 2.0 * ease_out(open);
        let (fy0, fy1) = ((cy - hy).round() as i32, (cy + hy).round() as i32);
        let frame = sc.pal.second.lerp(sc.pal.text, 0.3);
        let panel = sc.pal.bg.lerp(Rgb(4, 10, 12), 0.5);
        for y in fy0..=fy1 {
            for x in x0..=x1 {
                cv.tint(x, y, panel, open * 0.8);
            }
        }
        if open > 0.02 {
            for x in x0..=x1 {
                cv.puta(x, fy0, '─', frame, open);
                cv.puta(x, fy1, '─', frame, open);
            }
            for y in fy0..=fy1 {
                cv.puta(x0, y, '│', frame, open);
                cv.puta(x1, y, '│', frame, open);
            }
            cv.puta(x0, fy0, '┌', frame, open);
            cv.puta(x1, fy0, '┐', frame, open);
            cv.puta(x0, fy1, '└', frame, open);
            cv.puta(x1, fy1, '┘', frame, open);
        }

        // the passes of the beam: each one locks a share of the cells
        let (s0, s1) = (tm.enter * 0.12, tm.enter * 0.92);
        let passes = 4.0;
        let p = ((t - s0) / (s1 - s0)).clamp(0.0, 1.0) * passes;
        let beam_x = if p > 0.0 && p < passes { x0 as f32 + (p.fract()) * w } else { -100.0 };
        // re-scrambling at the end, right to left
        let scramble = smooth(0.0, 0.55, out);
        let bright = sc.pal.main.lerp(Rgb(255, 255, 255), 0.35);
        let noise_c = sc.pal.dim.lerp(sc.pal.main, 0.25);
        for y in (fy0 + 1)..fy1 {
            for x in (x0 + 1)..x1 {
                let k = hf(x, y, 121);
                // the pass in which this cell locks, and when in it
                let lock_pass = (k * passes).floor();
                let lx = x0 as f32 + (x - x0) as f32;
                let locked_at = (lock_pass + (lx - x0 as f32) / w) / passes;
                let lt = (p / passes - locked_at) * (s1 - s0);
                let relock = scramble > 0.0 && (1.0 - (x - x0) as f32 / w) * 0.8 + k * 0.2 < scramble;
                // the odd slip in the hold
                let slip = t > s1 && hf(x, y, (t * 2.0) as u32) > 0.9993;
                let glyph = sc.text.is_glyph(x, y);
                if lt > 0.0 && !relock && !slip {
                    if !glyph && lt < 0.45 {
                        // a cell going quiet: a fading dot
                        cv.puta(x, y, '·', noise_c, (1.0 - lt / 0.45) * 0.6 * open);
                    }
                    continue;
                }
                let speed = if relock { 22.0 } else { 6.0 + 18.0 * (1.0 - (p.fract() - (x - x0) as f32 / w).abs()).max(0.0) };
                let ch = SYM[(hash(x, y, (t * speed) as u32) % SYM.len() as u32) as usize];
                let near_beam = (1.0 - (x as f32 - beam_x).abs() / 3.0).max(0.0);
                let a = open * (0.35 + 0.25 * k + near_beam * 0.4) * if relock { 1.0 - smooth(0.6, 1.0, out) } else { 1.0 };
                cv.puta(x, y, ch, noise_c.lerp(bright, near_beam), a);
            }
        }
        // the beam itself
        if beam_x > 0.0 {
            for y in (fy0 + 1)..fy1 {
                cv.tint(beam_x as i32, y, sc.pal.main, 0.35 * open);
                cv.tint(beam_x as i32 - 1, y, sc.pal.main, 0.15 * open);
            }
            cv.puta(beam_x as i32, fy0, '▼', bright, open);
            cv.puta(beam_x as i32, fy1, '▲', bright, open);
        }

        // the locked letters
        for (i, g) in sc.text.glyphs.iter().enumerate() {
            if g.y <= fy0 || g.y >= fy1 {
                continue;
            }
            let (f, b) = sc.colors(g);
            let k = hf(g.x, g.y, 121);
            let lock_pass = (k * passes).floor();
            let locked_at = (lock_pass + (g.x - x0) as f32 / w) / passes;
            let lt = (p / passes - locked_at) * (s1 - s0);
            let relock = scramble > 0.0 && (1.0 - (g.x - x0) as f32 / w) * 0.8 + k * 0.2 < scramble;
            let slip = t > s1 && hf(g.x, g.y, (t * 2.0) as u32) > 0.9993;
            if lt <= 0.0 || relock || slip {
                continue;
            }
            let flash = (-lt * 5.0).exp();
            let shim = if gh(g, (t * 3.0) as u32) > 0.997 { 0.3 } else { 0.0 };
            sc.put(cv, g, g.x, g.y, f.lerp(Rgb(255, 255, 255), flash * 0.8 + shim), b, sc.a(i) * open.max(0.0));
        }

        // a status line under the panel
        if open > 0.5 && fy1 + 1 < sc.rows {
            let pct = ((p / passes) * 100.0).round() as i32;
            let s = if scramble > 0.0 {
                "CIFRANDO".to_string()
            } else if pct < 100 {
                format!("DESCIFRANDO {pct:>3}%")
            } else {
                "DESCIFRADO".to_string()
            };
            let bar_n = 16;
            let fill = ((p / passes) * bar_n as f32) as usize;
            let bar: String = (0..bar_n).map(|k| if k < fill { '▰' } else { '▱' }).collect();
            let line = format!("{s}  {bar}");
            let a = (open - 0.5) * 2.0 * (1.0 - scramble);
            label(cv, x1 - line.chars().count() as i32, fy1 + 1, &line, frame, a * 0.85);
        }
    }
}
