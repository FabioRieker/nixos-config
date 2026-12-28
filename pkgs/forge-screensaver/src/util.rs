//! Small shared helpers: colour, random numbers, noise and easing.

#[derive(Clone, Copy, PartialEq, Eq, Debug, Default)]
pub struct Rgb(pub u8, pub u8, pub u8);

impl Rgb {
    pub fn f(self) -> [f32; 3] {
        [self.0 as f32, self.1 as f32, self.2 as f32]
    }
    pub fn from_f(c: [f32; 3]) -> Rgb {
        let q = |v: f32| v.clamp(0.0, 255.0).round() as u8;
        Rgb(q(c[0]), q(c[1]), q(c[2]))
    }
    pub fn lerp(self, o: Rgb, t: f32) -> Rgb {
        let t = t.clamp(0.0, 1.0);
        let (a, b) = (self.f(), o.f());
        Rgb::from_f([
            a[0] + (b[0] - a[0]) * t,
            a[1] + (b[1] - a[1]) * t,
            a[2] + (b[2] - a[2]) * t,
        ])
    }
    pub fn scale(self, k: f32) -> Rgb {
        let a = self.f();
        Rgb::from_f([a[0] * k, a[1] * k, a[2] * k])
    }
    /// Relative luminance (WCAG).
    pub fn lum(self) -> f32 {
        let l = |v: u8| {
            let c = v as f32 / 255.0;
            if c <= 0.03928 {
                c / 12.92
            } else {
                ((c + 0.055) / 1.055).powf(2.4)
            }
        };
        0.2126 * l(self.0) + 0.7152 * l(self.1) + 0.0722 * l(self.2)
    }
    pub fn contrast(self, o: Rgb) -> f32 {
        let (a, b) = (self.lum(), o.lum());
        (a.max(b) + 0.05) / (a.min(b) + 0.05)
    }
    pub fn hex(s: &str) -> Option<Rgb> {
        let s = s.trim().trim_start_matches('#');
        if s.len() < 6 {
            return None;
        }
        let p = |i: usize| u8::from_str_radix(s.get(i..i + 2)?, 16).ok();
        Some(Rgb(p(0)?, p(2)?, p(4)?))
    }
    /// Lighten toward white until the contrast against `bg` reaches `want`.
    pub fn readable(self, bg: Rgb, want: f32) -> Rgb {
        let mut c = self;
        let mut k = 0.0;
        while c.contrast(bg) < want && k < 1.0 {
            k += 0.04;
            c = self.lerp(Rgb(255, 255, 255), k);
        }
        c
    }
    /// Saturation boost (k > 1) or wash-out (k < 1) around the grey value.
    pub fn saturate(self, k: f32) -> Rgb {
        let a = self.f();
        let g = (a[0] + a[1] + a[2]) / 3.0;
        Rgb::from_f([g + (a[0] - g) * k, g + (a[1] - g) * k, g + (a[2] - g) * k])
    }
    pub fn max_channel(self) -> u8 {
        self.0.max(self.1).max(self.2)
    }
}

/// Black body ramp: 0 black, then dark red, orange, yellow, 1 white.
pub fn heat(t: f32) -> Rgb {
    let t = t.clamp(0.0, 1.0);
    let stops = [
        (0.0, Rgb(0, 0, 0)),
        (0.18, Rgb(70, 8, 4)),
        (0.38, Rgb(170, 30, 8)),
        (0.58, Rgb(240, 100, 20)),
        (0.78, Rgb(255, 200, 80)),
        (1.0, Rgb(255, 250, 235)),
    ];
    for w in stops.windows(2) {
        if t <= w[1].0 {
            return w[0].1.lerp(w[1].1, (t - w[0].0) / (w[1].0 - w[0].0));
        }
    }
    stops[stops.len() - 1].1
}

pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Rng {
        let mut r = Rng(seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) ^ 0xD1B5_4A32_D192_ED03 | 1);
        r.u64();
        r
    }
    pub fn u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }
    pub fn f(&mut self) -> f32 {
        (self.u64() >> 40) as f32 / (1u64 << 24) as f32
    }
    pub fn range(&mut self, a: f32, b: f32) -> f32 {
        a + (b - a) * self.f()
    }
    pub fn below(&mut self, n: usize) -> usize {
        if n == 0 {
            0
        } else {
            (self.u64() % n as u64) as usize
        }
    }
    pub fn pick<T: Copy>(&mut self, s: &[T]) -> T {
        s[self.below(s.len())]
    }
    pub fn chance(&mut self, p: f32) -> bool {
        self.f() < p
    }
}

pub fn hash(x: i32, y: i32, s: u32) -> u32 {
    let mut h = (x as u32).wrapping_mul(0x8DA6_B343) ^ (y as u32).wrapping_mul(0xD816_3841) ^ s.wrapping_mul(0xCB1A_B31F);
    h ^= h >> 13;
    h = h.wrapping_mul(0x5BD1_E995);
    h ^= h >> 15;
    h
}

/// Hash to 0..1.
pub fn hf(x: i32, y: i32, s: u32) -> f32 {
    (hash(x, y, s) >> 8) as f32 / (1u32 << 24) as f32
}

/// Smooth value noise, 0..1.
pub fn noise(x: f32, y: f32, s: u32) -> f32 {
    let (xi, yi) = (x.floor(), y.floor());
    let (fx, fy) = (x - xi, y - yi);
    let (xi, yi) = (xi as i32, yi as i32);
    let u = fx * fx * (3.0 - 2.0 * fx);
    let v = fy * fy * (3.0 - 2.0 * fy);
    let a = hf(xi, yi, s);
    let b = hf(xi + 1, yi, s);
    let c = hf(xi, yi + 1, s);
    let d = hf(xi + 1, yi + 1, s);
    lerp(lerp(a, b, u), lerp(c, d, u), v)
}

pub fn fbm(x: f32, y: f32, s: u32, oct: u32) -> f32 {
    let (mut sum, mut amp, mut f, mut norm) = (0.0, 1.0, 1.0, 0.0);
    for o in 0..oct {
        sum += noise(x * f, y * f, s.wrapping_add(o * 101)) * amp;
        norm += amp;
        amp *= 0.5;
        f *= 2.03;
    }
    sum / norm
}

pub fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}
pub fn clamp01(x: f32) -> f32 {
    x.clamp(0.0, 1.0)
}
pub fn smooth(e0: f32, e1: f32, x: f32) -> f32 {
    let t = clamp01((x - e0) / (e1 - e0));
    t * t * (3.0 - 2.0 * t)
}
pub fn ease_out(t: f32) -> f32 {
    let t = clamp01(t);
    1.0 - (1.0 - t).powi(3)
}
pub fn ease_in(t: f32) -> f32 {
    let t = clamp01(t);
    t * t * t
}
pub fn ease_io(t: f32) -> f32 {
    let t = clamp01(t);
    if t < 0.5 {
        4.0 * t * t * t
    } else {
        1.0 - (-2.0 * t + 2.0).powi(3) / 2.0
    }
}

/// Character for a line at this angle (radians, screen space with square units).
pub fn slope_char(dx: f32, dy: f32) -> char {
    let a = dy.atan2(dx).to_degrees();
    let a = if a < 0.0 { a + 180.0 } else { a };
    if !(22.5..157.5).contains(&a) {
        '─'
    } else if a < 67.5 {
        '╲'
    } else if a < 112.5 {
        '│'
    } else {
        '╱'
    }
}
