//! The five session icons, drawn as shapes so they come out sharp at any
//! size: each is a test "is this point inside?" on a square from -1 to 1.

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Icon {
    Power,
    Restart,
    Lock,
    Moon,
    Logout,
}

fn ring(u: f32, v: f32, cx: f32, cy: f32, r0: f32, r1: f32) -> bool {
    let r = ((u - cx).powi(2) + (v - cy).powi(2)).sqrt();
    r >= r0 && r <= r1
}

fn tri(p: (f32, f32), a: (f32, f32), b: (f32, f32), c: (f32, f32)) -> bool {
    let s = |p: (f32, f32), q: (f32, f32), r: (f32, f32)| (p.0 - r.0) * (q.1 - r.1) - (q.0 - r.0) * (p.1 - r.1);
    let (d1, d2, d3) = (s(p, a, b), s(p, b, c), s(p, c, a));
    let neg = d1 < 0.0 || d2 < 0.0 || d3 < 0.0;
    let pos = d1 > 0.0 || d2 > 0.0 || d3 > 0.0;
    !(neg && pos)
}

fn rrect(u: f32, v: f32, x0: f32, y0: f32, x1: f32, y1: f32, r: f32) -> bool {
    if u < x0 || u > x1 || v < y0 || v > y1 {
        return false;
    }
    let cx = u.clamp(x0 + r, x1 - r);
    let cy = v.clamp(y0 + r, y1 - r);
    (u - cx).powi(2) + (v - cy).powi(2) <= r * r
}

impl Icon {
    /// Is (u, v) inside the icon? v grows downward.
    pub fn inside(self, u: f32, v: f32) -> bool {
        match self {
            Icon::Power => {
                let ang = u.atan2(-v); // 0 at the top
                (ring(u, v, 0.0, 0.08, 0.58, 0.82) && ang.abs() > 0.62) || (u.abs() < 0.12 && v > -0.92 && v < -0.02)
            }
            Icon::Restart => {
                let ang = u.atan2(-v);
                let body = ring(u, v, 0.0, 0.0, 0.56, 0.8) && !(ang > -0.75 && ang < 0.25);
                // the arrow head at the end of the stroke, pointing round
                let a: f32 = 0.25;
                let (p, t, n) = ((a.sin() * 0.68, -a.cos() * 0.68), (a.cos(), a.sin()), (a.sin(), -a.cos()));
                let tip = (p.0 + t.0 * 0.42, p.1 + t.1 * 0.42);
                let head = tri((u, v), tip, (p.0 + n.0 * 0.34, p.1 + n.1 * 0.34), (p.0 - n.0 * 0.34, p.1 - n.1 * 0.34));
                body || head
            }
            Icon::Lock => {
                let shackle = (ring(u, v, 0.0, -0.3, 0.27, 0.45) && v < -0.3) || ((u.abs() >= 0.27 && u.abs() <= 0.45) && (-0.3..0.05).contains(&v));
                let body = rrect(u, v, -0.66, -0.02, 0.66, 0.9, 0.14);
                let hole = ((u).powi(2) + (v - 0.36).powi(2)).sqrt() < 0.13 || (u.abs() < 0.055 && (0.36..0.66).contains(&v));
                shackle || (body && !hole)
            }
            Icon::Moon => (u * u + v * v).sqrt() < 0.8 && ((u - 0.38).powi(2) + (v + 0.26).powi(2)).sqrt() > 0.66,
            Icon::Logout => {
                let frame = rrect(u, v, -0.85, -0.85, 0.2, 0.85, 0.1) && !rrect(u, v, -0.67, -0.67, 0.4, 0.67, 0.04);
                let gap = u > -0.05 && v.abs() < 0.36;
                let shaft = (-0.4..0.55).contains(&u) && v.abs() < 0.11;
                let head = tri((u, v), (0.95, 0.0), (0.5, -0.36), (0.5, 0.36));
                (frame && !gap) || shaft || head
            }
        }
    }

    /// Coverage of the pixel (px, py) of a `n` x `n` grid, 0..1 (4x4 samples).
    pub fn cover(self, px: i32, py: i32, n: i32) -> f32 {
        let mut k = 0;
        for sy in 0..4 {
            for sx in 0..4 {
                let u = ((px as f32 + (sx as f32 + 0.5) / 4.0) / n as f32) * 2.0 - 1.0;
                let v = ((py as f32 + (sy as f32 + 0.5) / 4.0) / n as f32) * 2.0 - 1.0;
                k += self.inside(u * 1.08, v * 1.08) as i32;
            }
        }
        k as f32 / 16.0
    }
}

/// The icon as a crisp RGBA picture of `w` x `h` pixels (kept square and
/// centred), 4x4 samples a pixel; `col(v)` colours it from top (0) to
/// bottom (1).
pub fn rgba(icon: Icon, w: usize, h: usize, col: &dyn Fn(f32) -> [u8; 3]) -> Vec<u8> {
    let n = w.min(h).max(1) as f32;
    let (ox, oy) = ((w as f32 - n) / 2.0, (h as f32 - n) / 2.0);
    let mut out = vec![0u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let mut k = 0;
            for sy in 0..4 {
                for sx in 0..4 {
                    let u = ((x as f32 - ox + (sx as f32 + 0.5) / 4.0) / n) * 2.0 - 1.0;
                    let v = ((y as f32 - oy + (sy as f32 + 0.5) / 4.0) / n) * 2.0 - 1.0;
                    k += icon.inside(u * 1.08, v * 1.08) as u32;
                }
            }
            if k == 0 {
                continue;
            }
            let c = col(((y as f32 - oy) / n).clamp(0.0, 1.0));
            let i = (y * w + x) * 4;
            out[i..i + 3].copy_from_slice(&c);
            out[i + 3] = (k * 255 / 16) as u8;
        }
    }
    out
}
