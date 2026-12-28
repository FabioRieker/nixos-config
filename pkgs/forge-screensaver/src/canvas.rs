//! The cell grid every scene draws into.

use crate::util::{slope_char, Rgb};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Cell {
    pub ch: char,
    pub fg: Rgb,
    pub bg: Rgb,
}

pub struct Canvas {
    pub w: i32,
    pub h: i32,
    pub bg: Rgb,
    pub cells: Vec<Cell>,
}

impl Canvas {
    pub fn new(w: i32, h: i32, bg: Rgb) -> Canvas {
        let blank = Cell { ch: ' ', fg: bg, bg };
        Canvas { w, h, bg, cells: vec![blank; (w * h).max(0) as usize] }
    }
    pub fn clear(&mut self) {
        let blank = Cell { ch: ' ', fg: self.bg, bg: self.bg };
        self.cells.fill(blank);
    }
    #[inline]
    pub fn inside(&self, x: i32, y: i32) -> bool {
        x >= 0 && y >= 0 && x < self.w && y < self.h
    }
    #[inline]
    pub fn at(&mut self, x: i32, y: i32) -> Option<&mut Cell> {
        if self.inside(x, y) {
            let i = (y * self.w + x) as usize;
            Some(&mut self.cells[i])
        } else {
            None
        }
    }
    pub fn get(&self, x: i32, y: i32) -> Option<Cell> {
        if self.inside(x, y) {
            Some(self.cells[(y * self.w + x) as usize])
        } else {
            None
        }
    }
    /// Character faded in by `a` (0..1) against the cell background.
    pub fn puta(&mut self, x: i32, y: i32, ch: char, fg: Rgb, a: f32) {
        if a <= 0.02 {
            return;
        }
        if let Some(c) = self.at(x, y) {
            c.ch = ch;
            c.fg = c.bg.lerp(fg, a);
        }
    }
    pub fn put2(&mut self, x: i32, y: i32, ch: char, fg: Rgb, bg: Rgb) {
        if let Some(c) = self.at(x, y) {
            *c = Cell { ch, fg, bg };
        }
    }
    /// Blend the background toward `col` by `a`.
    pub fn tint(&mut self, x: i32, y: i32, col: Rgb, a: f32) {
        if a <= 0.004 {
            return;
        }
        if let Some(c) = self.at(x, y) {
            c.bg = c.bg.lerp(col, a);
        }
    }
    /// A thin line from one cell to another, drawn with slope characters.
    /// `frac` draws only the first part of it (0..1). Calls `ok` per cell
    /// to let the caller skip cells.
    pub fn line(&mut self, a: (f32, f32), b: (f32, f32), frac: f32, fg: Rgb, alpha: f32, ok: &dyn Fn(i32, i32) -> bool) {
        let (dx, dy) = (b.0 - a.0, b.1 - a.1);
        let ch = slope_char(dx, dy * 2.0);
        let n = (dx.abs().max(dy.abs()) * frac).ceil() as i32;
        let len = dx.abs().max(dy.abs()).max(1e-3);
        for i in 0..=n {
            let t = i as f32 / len;
            let (x, y) = ((a.0 + dx * t).round() as i32, (a.1 + dy * t).round() as i32);
            if ok(x, y) {
                self.puta(x, y, ch, fg, alpha);
            }
        }
    }
    /// Fade everything toward the background colour (scene fades).
    pub fn fade(&mut self, k: f32) {
        if k >= 0.999 {
            return;
        }
        let bg = self.bg;
        for c in &mut self.cells {
            c.fg = bg.lerp(c.fg, k);
            c.bg = bg.lerp(c.bg, k);
        }
    }
}
