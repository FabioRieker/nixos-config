//! Headless previews: frames drawn to pixels with the terminal font and
//! piped to ffmpeg, so a scene can be watched without opening a window.

use crate::canvas::{Canvas, Cell};
use crate::util::Rgb;
use std::collections::{HashMap, HashSet};

pub struct Raster {
    font: fontdue::Font,
    px: f32,
    pub cw: usize,
    pub chh: usize,
    base: i32,
    cache: HashMap<char, Vec<u8>>,
    pub fb: Vec<u8>,
    prev: Vec<Cell>,
    cols: usize,
    rows: usize,
    pub missing: HashSet<char>,
}

impl Raster {
    pub fn new(font_path: &str, px: f32, cols: usize, rows: usize) -> Result<Raster, String> {
        let data = std::fs::read(font_path).map_err(|e| format!("{font_path}: {e}"))?;
        let font = fontdue::Font::from_bytes(data, fontdue::FontSettings::default()).map_err(|e| e.to_string())?;
        let (cw, chh, base) = Self::metrics(&font, px);
        Ok(Raster {
            font,
            px,
            cw,
            chh,
            base,
            cache: HashMap::new(),
            fb: vec![0; cols * cw * rows * chh * 3],
            prev: Vec::new(),
            cols,
            rows,
            missing: HashSet::new(),
        })
    }

    pub fn metrics(font: &fontdue::Font, px: f32) -> (usize, usize, i32) {
        let lm = font.horizontal_line_metrics(px).unwrap();
        let cw = font.metrics('M', px).advance_width.round().max(1.0) as usize;
        let chh = (lm.ascent - lm.descent + lm.line_gap).ceil().max(1.0) as usize;
        (cw, chh, (lm.ascent + lm.line_gap / 2.0).round() as i32)
    }

    /// Cell size for a font file at a pixel size (to size the grid).
    pub fn cell_size(font_path: &str, px: f32) -> Option<(usize, usize)> {
        let data = std::fs::read(font_path).ok()?;
        let font = fontdue::Font::from_bytes(data, fontdue::FontSettings::default()).ok()?;
        let (w, h, _) = Self::metrics(&font, px);
        Some((w, h))
    }

    /// Draw one cell into a 32-bit little-endian XRGB/ARGB buffer (the
    /// lock screen's wl_shm buffers) at pixel (`x0`, `y0`).
    #[allow(dead_code)]
    pub fn blit(&mut self, c: Cell, buf: &mut [u8], stride: usize, x0: usize, y0: usize) {
        let (cw, chh) = (self.cw, self.chh);
        let (f, b) = (c.fg.f(), c.bg.f());
        if c.ch == ' ' {
            let px = [b[2] as u8, b[1] as u8, b[0] as u8, 255];
            for py in 0..chh {
                let o = (y0 + py) * stride + x0 * 4;
                if let Some(row) = buf.get_mut(o..o + cw * 4) {
                    row.chunks_exact_mut(4).for_each(|p| p.copy_from_slice(&px));
                }
            }
            return;
        }
        let m = self.mask(c.ch);
        // integer blending; most of a block character is all one or the
        // other colour
        let (fb, bb) = ([f[2] as u32, f[1] as u32, f[0] as u32], [b[2] as u32, b[1] as u32, b[0] as u32]);
        let fpx = [fb[0] as u8, fb[1] as u8, fb[2] as u8, 255];
        let bpx = [bb[0] as u8, bb[1] as u8, bb[2] as u8, 255];
        for py in 0..chh {
            let o = (y0 + py) * stride + x0 * 4;
            let Some(row) = buf.get_mut(o..o + cw * 4) else { continue };
            let mrow = &m[py * cw..py * cw + cw];
            for (p, &a) in row.chunks_exact_mut(4).zip(mrow) {
                match a {
                    0 => p.copy_from_slice(&bpx),
                    255 => p.copy_from_slice(&fpx),
                    a => {
                        let a = a as u32;
                        let na = 255 - a;
                        p[0] = ((bb[0] * na + fb[0] * a) / 255) as u8;
                        p[1] = ((bb[1] * na + fb[1] * a) / 255) as u8;
                        p[2] = ((bb[2] * na + fb[2] * a) / 255) as u8;
                        p[3] = 255;
                    }
                }
            }
        }
    }

    /// A character laid over what is already there (a wallpaper change):
    /// colour `fg` at strength `a`, clipped to `w` x `h` pixels.
    #[allow(dead_code, clippy::too_many_arguments)]
    pub fn blit_over(&mut self, ch: char, fg: Rgb, a: f32, buf: &mut [u8], stride: usize, x0: usize, y0: usize, w: usize, h: usize) {
        let cw = self.cw;
        let f = fg.f();
        let m = self.mask(ch).clone();
        for py in 0..h.min(self.chh) {
            let o = (y0 + py) * stride + x0 * 4;
            let Some(row) = buf.get_mut(o..o + w.min(cw) * 4) else { continue };
            for (px, p) in row.chunks_exact_mut(4).enumerate() {
                let k = m[py * cw + px] as f32 / 255.0 * a;
                if k <= 0.0 {
                    continue;
                }
                p[0] = (p[0] as f32 + (f[2] - p[0] as f32) * k) as u8;
                p[1] = (p[1] as f32 + (f[1] - p[1] as f32) * k) as u8;
                p[2] = (p[2] as f32 + (f[0] - p[2] as f32) * k) as u8;
            }
        }
    }

    pub fn width(&self) -> usize {
        self.cols * self.cw
    }
    pub fn height(&self) -> usize {
        self.rows * self.chh
    }

    /// Coverage mask (cw x chh) for a character. Block elements and shades
    /// are drawn exactly, as terminals do, so they tile without gaps.
    fn mask(&mut self, c: char) -> &Vec<u8> {
        if !self.cache.contains_key(&c) {
            let (w, h) = (self.cw, self.chh);
            let mut m = vec![0u8; w * h];
            let fill = |m: &mut Vec<u8>, x0: f32, y0: f32, x1: f32, y1: f32, v: u8| {
                let (x0, x1) = ((x0 * w as f32).round() as usize, (x1 * w as f32).round() as usize);
                let (y0, y1) = ((y0 * h as f32).round() as usize, (y1 * h as f32).round() as usize);
                for y in y0..y1.min(h) {
                    for x in x0..x1.min(w) {
                        m[y * w + x] = v;
                    }
                }
            };
            match c {
                '█' => fill(&mut m, 0., 0., 1., 1., 255),
                '▀' => fill(&mut m, 0., 0., 1., 0.5, 255),
                '▄' => fill(&mut m, 0., 0.5, 1., 1., 255),
                '▌' => fill(&mut m, 0., 0., 0.5, 1., 255),
                '▐' => fill(&mut m, 0.5, 0., 1., 1., 255),
                '░' => fill(&mut m, 0., 0., 1., 1., 64),
                '▒' => fill(&mut m, 0., 0., 1., 1., 128),
                '▓' => fill(&mut m, 0., 0., 1., 1., 192),
                '\u{2581}'..='\u{2587}' => {
                    let k = (c as u32 - 0x2580) as f32 / 8.0;
                    fill(&mut m, 0., 1. - k, 1., 1., 255)
                }
                '◢' | '◣' | '◤' | '◥' => {
                    // a triangle corner to corner, smoothed by 4x4 samples
                    for y in 0..h {
                        for x in 0..w {
                            let mut n = 0;
                            for sy in 0..4 {
                                for sx in 0..4 {
                                    let u = (x as f32 + (sx as f32 + 0.5) / 4.0) / w as f32;
                                    let v = (y as f32 + (sy as f32 + 0.5) / 4.0) / h as f32;
                                    let inside = match c {
                                        '◢' => u + v >= 1.0,
                                        '◤' => u + v < 1.0,
                                        '◣' => v >= u,
                                        _ => u > v,
                                    };
                                    n += inside as u32;
                                }
                            }
                            m[y * w + x] = (n * 255 / 16) as u8;
                        }
                    }
                }
                ' ' => {}
                _ => {
                    let c2 = if self.font.lookup_glyph_index(c) == 0 {
                        self.missing.insert(c);
                        '?'
                    } else {
                        c
                    };
                    let (mt, bm) = self.font.rasterize(c2, self.px);
                    let ox = mt.xmin;
                    let oy = self.base - (mt.ymin + mt.height as i32);
                    for y in 0..mt.height {
                        for x in 0..mt.width {
                            let (tx, ty) = (ox + x as i32, oy + y as i32);
                            if tx >= 0 && ty >= 0 && (tx as usize) < w && (ty as usize) < h {
                                m[ty as usize * w + tx as usize] = bm[y * mt.width + x];
                            }
                        }
                    }
                }
            }
            self.cache.insert(c, m);
        }
        &self.cache[&c]
    }

    /// Redraw the cells that changed.
    pub fn draw(&mut self, cv: &Canvas) {
        if self.prev.len() != cv.cells.len() {
            self.prev = vec![Cell { ch: '\0', fg: Rgb(1, 2, 3), bg: Rgb(3, 2, 1) }; cv.cells.len()];
        }
        let (cw, chh, fw) = (self.cw, self.chh, self.width());
        for y in 0..(cv.h as usize).min(self.rows) {
            for x in 0..(cv.w as usize).min(self.cols) {
                let i = y * cv.w as usize + x;
                let c = cv.cells[i];
                if self.prev[i] == c {
                    continue;
                }
                self.prev[i] = c;
                let m = self.mask(c.ch).clone();
                let (f, b) = (c.fg.f(), c.bg.f());
                for py in 0..chh {
                    let row = ((y * chh + py) * fw + x * cw) * 3;
                    for px in 0..cw {
                        let a = m[py * cw + px] as f32 / 255.0;
                        let o = row + px * 3;
                        self.fb[o] = (b[0] + (f[0] - b[0]) * a) as u8;
                        self.fb[o + 1] = (b[1] + (f[1] - b[1]) * a) as u8;
                        self.fb[o + 2] = (b[2] + (f[2] - b[2]) * a) as u8;
                    }
                }
            }
        }
    }
}
