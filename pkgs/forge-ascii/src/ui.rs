//! What the text-mode tools here share: a frame of half-block pixels with
//! text on top, the blurred wallpaper behind it, keyboard and mouse input
//! from the terminal, and headless recording.

use crate::canvas::{Canvas, Cell};
use crate::palette::Palette;
use crate::raster::Raster;
use crate::util::Rgb;
use std::io::{Read, Write};

/// A screen of cells, each two pixels tall (top and bottom half) with an
/// optional character drawn over them.
pub struct Frame {
    pub w: i32,
    pub h: i32,
    pub top: Vec<Rgb>,
    pub bot: Vec<Rgb>,
    pub ch: Vec<char>,
    pub fg: Vec<Rgb>,
}

impl Frame {
    pub fn new(w: i32, h: i32) -> Frame {
        let n = (w * h).max(0) as usize;
        Frame { w, h, top: vec![Rgb(0, 0, 0); n], bot: vec![Rgb(0, 0, 0); n], ch: vec![' '; n], fg: vec![Rgb(0, 0, 0); n] }
    }
    #[inline]
    pub fn idx(&self, x: i32, y: i32) -> Option<usize> {
        (x >= 0 && y >= 0 && x < self.w && y < self.h).then(|| (y * self.w + x) as usize)
    }
    pub fn fill(&mut self, c: Rgb) {
        self.top.fill(c);
        self.bot.fill(c);
        self.ch.fill(' ');
    }
    /// The backdrop: an image of w x 2h pixels, blended toward `tint` by `k`.
    pub fn backdrop(&mut self, img: &[Rgb], tint: Rgb, k: f32, fallback: Rgb) {
        let (w, h) = (self.w as usize, self.h as usize);
        for y in 0..h {
            for x in 0..w {
                let i = y * w + x;
                let (a, b) = if img.len() >= w * h * 2 {
                    (img[(2 * y) * w + x], img[(2 * y + 1) * w + x])
                } else {
                    (fallback, fallback)
                };
                self.top[i] = a.lerp(tint, k);
                self.bot[i] = b.lerp(tint, k);
                self.ch[i] = ' ';
            }
        }
    }
    /// One pixel (half a cell): column `x`, pixel row `py` (0..2h).
    pub fn px(&mut self, x: i32, py: i32, c: Rgb, a: f32) {
        if py < 0 {
            return;
        }
        if let Some(i) = self.idx(x, py / 2) {
            let p = if py % 2 == 0 { &mut self.top[i] } else { &mut self.bot[i] };
            *p = p.lerp(c, a);
        }
    }
    /// Blend both halves of a cell toward `c`.
    pub fn tint(&mut self, x: i32, y: i32, c: Rgb, a: f32) {
        if let Some(i) = self.idx(x, y) {
            self.top[i] = self.top[i].lerp(c, a);
            self.bot[i] = self.bot[i].lerp(c, a);
        }
    }
    /// A character in `c`, faded in by `a` against what is behind it.
    pub fn put(&mut self, x: i32, y: i32, ch: char, c: Rgb, a: f32) {
        if a <= 0.02 {
            return;
        }
        if let Some(i) = self.idx(x, y) {
            let back = self.top[i].lerp(self.bot[i], 0.5);
            self.ch[i] = ch;
            self.fg[i] = back.lerp(c, a);
        }
    }
    pub fn text(&mut self, x: i32, y: i32, s: &str, c: Rgb, a: f32) {
        for (k, ch) in s.chars().enumerate() {
            self.put(x + k as i32, y, ch, c, a);
        }
    }
    pub fn text_center(&mut self, cx: i32, y: i32, s: &str, c: Rgb, a: f32) {
        let n = s.chars().count() as i32;
        self.text(cx - n / 2, y, s, c, a);
    }
    /// A rounded box outline.
    pub fn boxed(&mut self, x0: i32, y0: i32, w: i32, h: i32, c: Rgb, a: f32, heavy: bool) {
        let (h_, v_, tl, tr, bl, br) = if heavy { ('━', '┃', '┏', '┓', '┗', '┛') } else { ('─', '│', '╭', '╮', '╰', '╯') };
        let (x1, y1) = (x0 + w - 1, y0 + h - 1);
        for x in x0 + 1..x1 {
            self.put(x, y0, h_, c, a);
            self.put(x, y1, h_, c, a);
        }
        for y in y0 + 1..y1 {
            self.put(x0, y, v_, c, a);
            self.put(x1, y, v_, c, a);
        }
        self.put(x0, y0, tl, c, a);
        self.put(x1, y0, tr, c, a);
        self.put(x0, y1, bl, c, a);
        self.put(x1, y1, br, c, a);
    }
    /// Fade everything toward `c` (k = 1 keeps it, 0 is all `c`).
    pub fn fade(&mut self, c: Rgb, k: f32) {
        if k >= 0.999 {
            return;
        }
        for i in 0..self.top.len() {
            self.top[i] = c.lerp(self.top[i], k);
            self.bot[i] = c.lerp(self.bot[i], k);
            self.fg[i] = c.lerp(self.fg[i], k);
        }
    }
    /// Into the screensaver's cell grid (for terminal output and rasters).
    pub fn to_canvas(&self, cv: &mut Canvas) {
        if cv.w != self.w || cv.h != self.h {
            *cv = Canvas::new(self.w, self.h, Rgb(0, 0, 0));
        }
        for i in 0..self.top.len() {
            let (t, b) = (self.top[i], self.bot[i]);
            cv.cells[i] = if self.ch[i] != ' ' {
                Cell { ch: self.ch[i], fg: self.fg[i], bg: t.lerp(b, 0.5) }
            } else if t == b {
                Cell { ch: ' ', fg: t, bg: b }
            } else {
                Cell { ch: '▀', fg: t, bg: b }
            };
        }
    }
}

/// The current wallpaper's still picture (HyDE keeps a PNG of it).
pub fn wallpaper_path() -> Option<String> {
    if let Ok(p) = std::env::var("FORGE_ASCII_WALLPAPER") {
        return Some(p);
    }
    let cache = std::env::var("XDG_CACHE_HOME").unwrap_or_else(|_| format!("{}/.cache", std::env::var("HOME").unwrap_or_default()));
    for p in [format!("{cache}/hyde/wall.set.png"), format!("{cache}/hyde/wall.set")] {
        if std::path::Path::new(&p).exists() {
            return Some(p);
        }
    }
    None
}

fn cache_dir() -> String {
    let cache = std::env::var("XDG_CACHE_HOME").unwrap_or_else(|_| format!("{}/.cache", std::env::var("HOME").unwrap_or_default()));
    format!("{cache}/forge-ascii")
}

/// The wallpaper scaled to `w` x `h` pixels and softened, from the cache
/// when the wallpaper has not changed (instant), else made with ImageMagick.
pub fn wallpaper_pixels(w: usize, h: usize, cached_only: bool) -> Option<Vec<Rgb>> {
    let path = wallpaper_path()?;
    let real = std::fs::canonicalize(&path).ok()?;
    let mtime = std::fs::metadata(&real).ok()?.modified().ok()?.duration_since(std::time::UNIX_EPOCH).ok()?.as_secs();
    let key = format!("{} {mtime} {w}x{h}\n", real.display());
    let dir = cache_dir();
    let (kf, df) = (format!("{dir}/backdrop-{w}x{h}.key"), format!("{dir}/backdrop-{w}x{h}.rgb"));
    let raw = match (std::fs::read_to_string(&kf), std::fs::read(&df)) {
        (Ok(k), Ok(d)) if k == key && d.len() == w * h * 3 => d,
        _ if cached_only => return None,
        _ => {
            let out = std::process::Command::new("magick")
                .arg(format!("{}[0]", real.display()))
                .args(["-resize", &format!("{w}x{h}^"), "-gravity", "center", "-extent", &format!("{w}x{h}"), "-blur", "0x1.2", "-depth", "8", "rgb:-"])
                .stderr(std::process::Stdio::null())
                .output()
                .ok()?;
            if !out.status.success() || out.stdout.len() != w * h * 3 {
                return None;
            }
            let _ = std::fs::create_dir_all(&dir);
            let _ = std::fs::write(&df, &out.stdout);
            let _ = std::fs::write(&kf, &key);
            out.stdout
        }
    };
    Some(raw.chunks_exact(3).map(|p| Rgb(p[0], p[1], p[2])).collect())
}

/// Keys and the mouse, as read from the terminal.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Ev {
    Left,
    Right,
    Up,
    Down,
    Tab,
    BackTab,
    Enter,
    Esc,
    Char(char),
    /// pointer moved over cell (x, y), 0-based
    Hover(i32, i32),
    /// left button pressed on cell (x, y)
    Click(i32, i32),
    FocusOut,
    Other,
}

/// Split what the terminal sent into events. A lone ESC is the Escape key.
pub fn parse_input(b: &[u8]) -> Vec<Ev> {
    let mut out = Vec::new();
    let mut i = 0;
    while i < b.len() {
        let c = b[i];
        if c == 0x1b {
            if i + 1 >= b.len() {
                out.push(Ev::Esc);
                i += 1;
                continue;
            }
            let n = b[i + 1];
            if n == b'[' || n == b'O' {
                // CSI / SS3: parameters, then a final byte 0x40..0x7e
                let mut j = i + 2;
                while j < b.len() && !(0x40..=0x7e).contains(&b[j]) {
                    j += 1;
                }
                if j >= b.len() {
                    break;
                }
                let params = &b[i + 2..j];
                let fin = b[j];
                let ev = match (fin, params) {
                    (b'C', _) => Ev::Right,
                    (b'D', _) => Ev::Left,
                    (b'A', _) => Ev::Up,
                    (b'B', _) => Ev::Down,
                    (b'Z', _) => Ev::BackTab,
                    (b'O', []) => Ev::FocusOut,
                    (b'M', p) | (b'm', p) if p.first() == Some(&b'<') => {
                        let s = String::from_utf8_lossy(&p[1..]);
                        let v: Vec<i32> = s.split(';').filter_map(|x| x.parse().ok()).collect();
                        if v.len() == 3 {
                            let (btn, x, y) = (v[0], v[1] - 1, v[2] - 1);
                            if fin == b'M' && btn == 0 {
                                Ev::Click(x, y)
                            } else if fin == b'M' && btn & 32 != 0 {
                                Ev::Hover(x, y)
                            } else {
                                Ev::Other
                            }
                        } else {
                            Ev::Other
                        }
                    }
                    (b'u', p) => {
                        // kitty keyboard protocol: codepoint[;mods]u
                        let s = String::from_utf8_lossy(p);
                        match s.split(';').next().and_then(|x| x.parse::<u32>().ok()) {
                            Some(27) => Ev::Esc,
                            Some(13) => Ev::Enter,
                            Some(9) => Ev::Tab,
                            Some(c) => char::from_u32(c).map(Ev::Char).unwrap_or(Ev::Other),
                            None => Ev::Other,
                        }
                    }
                    _ => Ev::Other,
                };
                out.push(ev);
                i = j + 1;
                continue;
            }
            // ESC + key (Alt+key): treat as Escape followed by the key
            out.push(Ev::Esc);
            i += 1;
            continue;
        }
        let ev = match c {
            b'\r' | b'\n' | b' ' => Ev::Enter,
            b'\t' => Ev::Tab,
            0x03 | 0x04 => Ev::Esc,
            _ => {
                // one UTF-8 character
                let len = match c {
                    0..=0x7f => 1,
                    0xc0..=0xdf => 2,
                    0xe0..=0xef => 3,
                    _ => 4,
                };
                let s = String::from_utf8_lossy(&b[i..(i + len).min(b.len())]).to_string();
                i += len;
                out.push(s.chars().next().map(Ev::Char).unwrap_or(Ev::Other));
                continue;
            }
        };
        out.push(ev);
        i += 1;
    }
    out
}

/// Wait up to `ms` for input and return the events.
pub fn read_events(ms: i32) -> Option<Vec<Ev>> {
    let mut fds = libc::pollfd { fd: libc::STDIN_FILENO, events: libc::POLLIN, revents: 0 };
    let r = unsafe { libc::poll(&mut fds, 1, ms.max(0)) };
    if r <= 0 {
        return Some(Vec::new());
    }
    if fds.revents & (libc::POLLHUP | libc::POLLERR) != 0 {
        return None;
    }
    let mut buf = [0u8; 1024];
    let n = std::io::stdin().read(&mut buf).ok()?;
    if n == 0 {
        return None;
    }
    Some(parse_input(&buf[..n]))
}

/// A scripted session for tests and previews: "right right enter wait:1 esc".
/// Each step happens `gap` seconds after the previous one.
pub fn script(s: &str, gap: f32) -> Vec<(f32, String)> {
    let mut t = 0.6f32;
    let mut out = Vec::new();
    for tok in s.split_whitespace() {
        if let Some(w) = tok.strip_prefix("wait:") {
            t += w.parse::<f32>().unwrap_or(0.5);
            continue;
        }
        out.push((t, tok.to_string()));
        t += gap;
    }
    out
}

/// Headless video or still: frames drawn with the terminal font, encoded by ffmpeg.
pub struct Recorder {
    pub r: Raster,
    ff: std::process::Child,
    pub cols: i32,
    pub rows: i32,
    cv: Canvas,
}

pub const DEFAULT_FONT: &str = "/run/current-system/sw/share/X11/fonts/CaskaydiaCoveNerdFontMono-Regular.ttf";

impl Recorder {
    /// `screen` in pixels and the font size in pixels give the grid.
    pub fn new(out: &str, screen: (usize, usize), px: f32, fps: f32, size: Option<(usize, usize)>) -> Result<Recorder, String> {
        let font = std::env::var("FORGE_SCREENSAVER_FONT").unwrap_or_else(|_| DEFAULT_FONT.into());
        let (cw, chh) = Raster::cell_size(&font, px).ok_or(format!("cannot read font {font}"))?;
        let (cols, rows) = (screen.0 / cw, screen.1 / chh);
        let r = Raster::new(&font, px, cols, rows)?;
        let (w, h) = (r.width(), r.height());
        let (ow, oh) = size.unwrap_or((w & !1, h & !1));
        let mut args: Vec<String> = ["-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s"].iter().map(|s| s.to_string()).collect();
        args.push(format!("{w}x{h}"));
        args.extend(["-r".into(), format!("{fps}"), "-i".into(), "-".into(), "-vf".into(), format!("scale={ow}:{oh}:flags=lanczos")]);
        if out.ends_with(".png") {
            args.extend(["-frames:v".into(), "1".into(), "-update".into(), "1".into()]);
        } else {
            args.extend(["-c:v", "libx264", "-preset", "medium", "-crf", "24", "-pix_fmt", "yuv420p", "-movflags", "+faststart"].iter().map(|s| s.to_string()));
        }
        args.push(out.to_string());
        let ff = std::process::Command::new("ffmpeg").args(&args).stdin(std::process::Stdio::piped()).spawn().map_err(|e| format!("ffmpeg: {e}"))?;
        Ok(Recorder { r, ff, cols: cols as i32, rows: rows as i32, cv: Canvas::new(cols as i32, rows as i32, Rgb(0, 0, 0)) })
    }
    pub fn frame(&mut self, f: &Frame) -> bool {
        self.frame_with(f, &[])
    }
    /// A frame with pictures over it, as kitty shows them: (cell x, cell y,
    /// width, height in pixels, RGBA).
    pub fn frame_with(&mut self, f: &Frame, pics: &[(i32, i32, usize, usize, &[u8])]) -> bool {
        f.to_canvas(&mut self.cv);
        self.r.draw(&self.cv);
        let mut fb = self.r.fb.clone();
        let fw = self.r.width();
        let fh = self.r.height();
        for &(cx, cy, w, h, px) in pics {
            let (x0, y0) = (cx * self.r.cw as i32, cy * self.r.chh as i32);
            for y in 0..h {
                for x in 0..w {
                    let (tx, ty) = (x0 + x as i32, y0 + y as i32);
                    if tx < 0 || ty < 0 || tx as usize >= fw || ty as usize >= fh {
                        continue;
                    }
                    let s = (y * w + x) * 4;
                    let a = px[s + 3] as f32 / 255.0;
                    if a <= 0.0 {
                        continue;
                    }
                    let o = (ty as usize * fw + tx as usize) * 3;
                    for k in 0..3 {
                        fb[o + k] = (fb[o + k] as f32 * (1.0 - a) + px[s + k] as f32 * a) as u8;
                    }
                }
            }
        }
        self.ff.stdin.as_mut().map(|s| s.write_all(&fb).is_ok()).unwrap_or(false)
    }
    /// A frame already in pixels (RGB, the raster's size).
    pub fn raw(&mut self, fb: &[u8]) -> bool {
        self.ff.stdin.as_mut().map(|s| s.write_all(fb).is_ok()).unwrap_or(false)
    }
    pub fn finish(mut self) -> bool {
        drop(self.ff.stdin.take());
        self.ff.wait().map(|s| s.success()).unwrap_or(false)
    }
}

/// Simple `--key value` / `--flag` arguments.
pub struct Args {
    pub pos: Vec<String>,
    pub kv: std::collections::HashMap<String, String>,
}

impl Args {
    pub fn parse(flags: &[&str]) -> Args {
        let mut it = std::env::args().skip(1);
        let mut a = Args { pos: Vec::new(), kv: Default::default() };
        while let Some(x) = it.next() {
            if let Some(k) = x.strip_prefix("--") {
                if let Some((k, v)) = k.split_once('=') {
                    a.kv.insert(k.into(), v.into());
                } else if flags.contains(&k) {
                    a.kv.insert(k.into(), "1".into());
                } else {
                    a.kv.insert(k.into(), it.next().unwrap_or_default());
                }
            } else {
                a.pos.push(x);
            }
        }
        a
    }
    pub fn has(&self, k: &str) -> bool {
        self.kv.contains_key(k)
    }
    pub fn get(&self, k: &str) -> Option<&str> {
        self.kv.get(k).map(|s| s.as_str())
    }
    pub fn num<T: std::str::FromStr>(&self, k: &str, d: T) -> T {
        self.kv.get(k).and_then(|v| v.parse().ok()).unwrap_or(d)
    }
    pub fn wh(&self, k: &str) -> Option<(usize, usize)> {
        let (w, h) = self.kv.get(k)?.split_once('x')?;
        Some((w.parse().ok()?, h.parse().ok()?))
    }
}

/// The palette, or the built-in one for tests (`--no-palette`).
pub fn palette(a: &Args) -> Palette {
    if a.has("no-palette") {
        Palette::fallback()
    } else {
        Palette::load()
    }
}

/// Seconds since the epoch, for seeds.
pub fn now_seed() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_nanos() as u64).unwrap_or(1) ^ std::process::id() as u64
}

/// Cell size in pixels, as the terminal reports it.
pub fn cell_px() -> Option<(usize, usize)> {
    let mut ws: libc::winsize = unsafe { std::mem::zeroed() };
    let r = unsafe { libc::ioctl(libc::STDOUT_FILENO, libc::TIOCGWINSZ, &mut ws) };
    (r == 0 && ws.ws_xpixel > 0 && ws.ws_col > 0 && ws.ws_row > 0).then(|| (ws.ws_xpixel as usize / ws.ws_col as usize, ws.ws_ypixel as usize / ws.ws_row as usize))
}

pub fn base64(data: &[u8]) -> String {
    const T: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut o = String::with_capacity(data.len() * 4 / 3 + 4);
    for c in data.chunks(3) {
        let b = [c[0], *c.get(1).unwrap_or(&0), *c.get(2).unwrap_or(&0)];
        let n = (b[0] as u32) << 16 | (b[1] as u32) << 8 | b[2] as u32;
        o.push(T[(n >> 18) as usize & 63] as char);
        o.push(T[(n >> 12) as usize & 63] as char);
        o.push(if c.len() > 1 { T[(n >> 6) as usize & 63] as char } else { '=' });
        o.push(if c.len() > 2 { T[n as usize & 63] as char } else { '=' });
    }
    o
}

/// kitty's graphics protocol: send an RGBA picture under `id` (not shown).
pub fn kitty_send(id: u32, w: usize, h: usize, rgba: &[u8]) -> Vec<u8> {
    let b = base64(rgba);
    let mut out = Vec::with_capacity(b.len() + 256);
    let chunks: Vec<&[u8]> = b.as_bytes().chunks(4096).collect();
    for (k, c) in chunks.iter().enumerate() {
        let more = (k + 1 < chunks.len()) as u8;
        if k == 0 {
            let _ = write!(out, "\x1b_Ga=t,f=32,s={w},v={h},i={id},q=2,m={more};");
        } else {
            let _ = write!(out, "\x1b_Gm={more};");
        }
        out.extend_from_slice(c);
        out.extend_from_slice(b"\x1b\\");
    }
    out
}

/// Show picture `id` with its top-left corner on cell (x, y), above the text.
pub fn kitty_place(id: u32, x: i32, y: i32) -> Vec<u8> {
    format!("\x1b7\x1b[{};{}H\x1b_Ga=p,i={id},p=1,C=1,z=1,q=2\x1b\\\x1b8", y + 1, x + 1).into_bytes()
}

/// Take picture `id` off the screen (it stays loaded).
pub fn kitty_hide(id: u32) -> Vec<u8> {
    format!("\x1b_Ga=d,d=i,i={id},q=2\x1b\\").into_bytes()
}

/// Forget every picture.
pub fn kitty_clear() -> Vec<u8> {
    b"\x1b_Ga=d,d=A,q=2\x1b\\".to_vec()
}
