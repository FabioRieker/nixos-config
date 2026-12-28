//! How each wallpaper is framed on the screen, the picker's side of
//! forge-wallscale (which cuts the pictures) and forge-wallapply (videos).
//!
//! ~/.config/forge/wallpaper-adjust holds one line per wallpaper that is not
//! simply centred, keyed by the real file (a favourite's link shares it):
//!
//!   mode=fill x=0.500 y=0.300 zoom=1.200<TAB>/path/to/the/picture
//!
//!   mode   fill (cover the screen) or fit (the whole picture, over a
//!          blurred copy of itself)
//!   x, y   where the cut sits in the part that does not fit: 0 left/top,
//!          0.5 centred, 1 right/bottom
//!   zoom   1 or more
//!
//! and how it looks (a picture's screen copy is made with it, a video gets
//! the same through mpv):
//!
//!   bright, contrast, sat   -100 to 100, 0 unchanged
//!   blur                    0 to 100 (0.3 screen pixels of radius each)
//!   tint, amount            a colour (rrggbb) laid over it, 0 to 100 %
//!   speed                   videos, 0.25 to 2
//!
//! Keys this module does not know are kept as they are.

use std::fs;
use std::path::{Path, PathBuf};

use crate::data::config_dir;

pub const ZOOM_MAX: f64 = 4.0;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Mode {
    Fill,
    Fit,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Framing {
    pub mode: Mode,
    pub x: f64,
    pub y: f64,
    pub zoom: f64,
}

impl Default for Framing {
    fn default() -> Framing {
        Framing { mode: Mode::Fill, x: 0.5, y: 0.5, zoom: 1.0 }
    }
}

const KEYS: [&str; 11] = ["mode", "x", "y", "zoom", "bright", "contrast", "sat", "blur", "tint", "amount", "speed"];

/// How a wallpaper looks, over its framing.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Look {
    pub bright: i32,
    pub contrast: i32,
    pub sat: i32,
    pub blur: i32,
    pub tint: Option<[u8; 3]>,
    pub amount: i32,
    pub speed: f64,
}

impl Default for Look {
    fn default() -> Look {
        Look { bright: 0, contrast: 0, sat: 0, blur: 0, tint: None, amount: 0, speed: 1.0 }
    }
}

pub fn parse_hex(v: &str) -> Option<[u8; 3]> {
    if v.len() != 6 || !v.chars().all(|c| c.is_ascii_hexdigit()) {
        return None;
    }
    let b = |i: usize| u8::from_str_radix(&v[i..i + 2], 16).ok();
    Some([b(0)?, b(2)?, b(4)?])
}

impl Look {
    pub fn clamped(self) -> Look {
        let mut l = Look {
            bright: self.bright.clamp(-100, 100),
            contrast: self.contrast.clamp(-100, 100),
            sat: self.sat.clamp(-100, 100),
            blur: self.blur.clamp(0, 100),
            tint: self.tint,
            amount: self.amount.clamp(0, 100),
            speed: ((self.speed.clamp(0.25, 2.0)) * 100.0).round() / 100.0,
        };
        if l.tint.is_none() || l.amount == 0 {
            l.tint = None;
            l.amount = 0;
        }
        l
    }

    pub fn is_default(&self) -> bool {
        self.clamped() == Look::default()
    }

    fn from_fields(fields: &[(String, String)]) -> Look {
        let mut l = Look::default();
        let int = |v: &str, lo: i32, hi: i32| v.parse::<i32>().ok().filter(|n| (lo..=hi).contains(n));
        for (k, v) in fields {
            match k.as_str() {
                "bright" => l.bright = int(v, -100, 100).unwrap_or(0),
                "contrast" => l.contrast = int(v, -100, 100).unwrap_or(0),
                "sat" => l.sat = int(v, -100, 100).unwrap_or(0),
                "blur" => l.blur = int(v, 0, 100).unwrap_or(0),
                "amount" => l.amount = int(v, 0, 100).unwrap_or(0),
                "tint" => l.tint = parse_hex(v),
                "speed" => {
                    l.speed = v.parse::<f64>().ok().filter(|n| (0.25..=2.0).contains(n)).unwrap_or(1.0);
                }
                _ => {}
            }
        }
        l.clamped()
    }

    fn to_fields(self) -> Vec<(String, String)> {
        let l = self.clamped();
        let mut f = vec![];
        let mut put = |k: &str, v: String| f.push((k.to_string(), v));
        if l.bright != 0 {
            put("bright", l.bright.to_string());
        }
        if l.contrast != 0 {
            put("contrast", l.contrast.to_string());
        }
        if l.sat != 0 {
            put("sat", l.sat.to_string());
        }
        if l.blur != 0 {
            put("blur", l.blur.to_string());
        }
        if let Some([r, g, b]) = l.tint {
            put("tint", format!("{r:02x}{g:02x}{b:02x}"));
            put("amount", l.amount.to_string());
        }
        if l.speed != 1.0 {
            put("speed", format!("{:.2}", l.speed));
        }
        f
    }

    /// One pixel (0-255 RGB) as forge-wallscale's ImageMagick steps make it,
    /// for the preview: brightness and contrast, saturation, then the tint
    /// (blur is drawn separately).
    pub fn pixel(&self, p: [u8; 3]) -> [u8; 3] {
        let mut c = [p[0] as f64 / 255.0, p[1] as f64 / 255.0, p[2] as f64 / 255.0];
        if self.bright != 0 || self.contrast != 0 {
            // -brightness-contrast: a line through the middle grey
            let b = self.bright as f64;
            let slope = (((self.contrast as f64 + 100.0) * std::f64::consts::PI / 400.0).tan()).max(0.0);
            let icept = b / 100.0 + ((100.0 - b) / 200.0) * (1.0 - slope);
            for v in c.iter_mut() {
                *v = (*v * slope + icept).clamp(0.0, 1.0);
            }
        }
        if self.sat != 0 {
            // -modulate 100,S: HSL saturation times S %
            let (h, s, l) = to_hsl(c);
            c = from_hsl(h, (s * (100.0 + self.sat as f64) / 100.0).clamp(0.0, 1.0), l);
        }
        if let (Some(t), true) = (self.tint, self.amount > 0) {
            let a = self.amount as f64 / 100.0;
            for (v, t) in c.iter_mut().zip(t) {
                *v = *v * (1.0 - a) + t as f64 / 255.0 * a;
            }
        }
        [(c[0] * 255.0).round() as u8, (c[1] * 255.0).round() as u8, (c[2] * 255.0).round() as u8]
    }
}

fn to_hsl(c: [f64; 3]) -> (f64, f64, f64) {
    let (mx, mn) = (c[0].max(c[1]).max(c[2]), c[0].min(c[1]).min(c[2]));
    let l = (mx + mn) / 2.0;
    let d = mx - mn;
    if d < 1e-9 {
        return (0.0, 0.0, l);
    }
    let s = if l > 0.5 { d / (2.0 - mx - mn) } else { d / (mx + mn) };
    let h = if mx == c[0] {
        (c[1] - c[2]) / d + if c[1] < c[2] { 6.0 } else { 0.0 }
    } else if mx == c[1] {
        (c[2] - c[0]) / d + 2.0
    } else {
        (c[0] - c[1]) / d + 4.0
    };
    (h / 6.0, s, l)
}

fn from_hsl(h: f64, s: f64, l: f64) -> [f64; 3] {
    if s < 1e-9 {
        return [l, l, l];
    }
    let q = if l < 0.5 { l * (1.0 + s) } else { l + s - l * s };
    let p = 2.0 * l - q;
    let f = |t: f64| {
        let t = t.rem_euclid(1.0);
        if t < 1.0 / 6.0 {
            p + (q - p) * 6.0 * t
        } else if t < 0.5 {
            q
        } else if t < 2.0 / 3.0 {
            p + (q - p) * (2.0 / 3.0 - t) * 6.0
        } else {
            p
        }
    };
    [f(h + 1.0 / 3.0), f(h), f(h - 1.0 / 3.0)]
}

/// Everything saved for one wallpaper.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Adjust {
    pub framing: Framing,
    pub look: Look,
}

impl Framing {
    /// Within range, rounded the way it is written.
    pub fn clamped(self) -> Framing {
        let r = |v: f64| (v * 1000.0).round() / 1000.0;
        Framing {
            mode: self.mode,
            x: r(self.x.clamp(0.0, 1.0)),
            y: r(self.y.clamp(0.0, 1.0)),
            zoom: r(self.zoom.clamp(1.0, ZOOM_MAX)),
        }
    }

    pub fn is_default(&self) -> bool {
        *self == Framing::default()
    }

    /// Read from a line's fields; anything missing or out of range keeps
    /// its default (as forge-wallscale does).
    fn from_fields(fields: &[(String, String)]) -> Framing {
        let mut f = Framing::default();
        let num = |v: &str| v.parse::<f64>().ok().filter(|n| n.is_finite() && *n >= 0.0);
        for (k, v) in fields {
            match k.as_str() {
                "mode" if v == "fill" => f.mode = Mode::Fill,
                "mode" if v == "fit" => f.mode = Mode::Fit,
                "x" => {
                    if let Some(n) = num(v).filter(|n| *n <= 1.0) {
                        f.x = n
                    }
                }
                "y" => {
                    if let Some(n) = num(v).filter(|n| *n <= 1.0) {
                        f.y = n
                    }
                }
                "zoom" => {
                    if let Some(n) = num(v).filter(|n| (1.0..=8.0).contains(n)) {
                        f.zoom = n
                    }
                }
                _ => {}
            }
        }
        f
    }

    fn to_fields(self) -> Vec<(String, String)> {
        if self.is_default() {
            return vec![];
        }
        let f = self.clamped();
        vec![
            ("mode".into(), if f.mode == Mode::Fit { "fit" } else { "fill" }.into()),
            ("x".into(), format!("{:.3}", f.x)),
            ("y".into(), format!("{:.3}", f.y)),
            ("zoom".into(), format!("{:.3}", f.zoom)),
        ]
    }
}

pub fn file() -> PathBuf {
    std::env::var_os("FORGE_WALL_ADJUST")
        .map(PathBuf::from)
        .unwrap_or_else(|| config_dir().join("forge/wallpaper-adjust"))
}

/// The real file behind a wallpaper (favourites are links).
pub fn key(p: &Path) -> PathBuf {
    fs::canonicalize(p).unwrap_or_else(|_| p.to_path_buf())
}

type Fields = Vec<(String, String)>;

fn parse_line(line: &str) -> Option<(Fields, &str)> {
    if line.starts_with('#') {
        return None;
    }
    let (fields, path) = line.split_once('\t')?;
    let fields = fields
        .split_whitespace()
        .filter_map(|kv| kv.split_once('='))
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect();
    Some((fields, path))
}

/// What is saved for `path` in the text of the file (the last line wins).
pub fn read_from(text: &str, path: &Path) -> Adjust {
    let p = path.to_string_lossy();
    text.lines()
        .filter_map(parse_line)
        .filter(|(_, lp)| *lp == p)
        .last()
        .map(|(f, _)| Adjust { framing: Framing::from_fields(&f), look: Look::from_fields(&f) })
        .unwrap_or_default()
}

/// The file's text with `path` set to `adj`: its line updated in place
/// (other keys kept), dropped when nothing is left on it, or added.
pub fn write_into(text: &str, path: &Path, adj: Adjust) -> String {
    let p = path.to_string_lossy();
    let mut out: Vec<String> = vec![];
    let mut kept: Fields = vec![];
    for line in text.lines() {
        match parse_line(line) {
            Some((fields, lp)) if lp == p => {
                // every line for this file folds into one
                for (k, v) in fields {
                    kept.retain(|(k2, _)| *k2 != k);
                    kept.push((k, v));
                }
            }
            _ => out.push(line.to_string()),
        }
    }
    kept.retain(|(k, _)| !KEYS.contains(&k.as_str()));
    let mut fields = adj.framing.to_fields();
    fields.extend(adj.look.to_fields());
    fields.extend(kept);
    if !fields.is_empty() {
        let f: Vec<String> = fields.iter().map(|(k, v)| format!("{k}={v}")).collect();
        out.push(format!("{}\t{p}", f.join(" ")));
    }
    if out.is_empty() {
        return String::new();
    }
    out.join("\n") + "\n"
}

pub fn load(wallpaper: &Path) -> Adjust {
    read_from(&fs::read_to_string(file()).unwrap_or_default(), &key(wallpaper))
}

pub fn save(wallpaper: &Path, adj: Adjust) -> std::io::Result<()> {
    let path = file();
    let old = fs::read_to_string(&path).unwrap_or_default();
    let mut text = write_into(&old, &key(wallpaper), adj);
    if old.is_empty() && !text.is_empty() {
        text = "# Wallpaper framing, written by the wallpaper picker (Alt+A on a wallpaper).\n".to_string() + &text;
    }
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("tmp");
    fs::write(&tmp, text)?;
    fs::rename(&tmp, &path)
}

/// The part of a `w`x`h` picture shown on an `sw`x`sh` screen, in picture
/// pixels, and the size it takes on the screen (smaller than the screen
/// only when fitted). Same sums as forge-wallscale, without the rounding.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Cut {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
    pub screen_w: f64,
    pub screen_h: f64,
}

pub fn cut(w: f64, h: f64, sw: f64, sh: f64, f: Framing) -> Cut {
    let (a, b) = (sw / w, sh / h);
    let s = if f.mode == Mode::Fit { a.min(b) } else { a.max(b) } * f.zoom;
    let cw = (sw / s).min(w);
    let ch = (sh / s).min(h);
    Cut {
        x: f.x * (w - cw),
        y: f.y * (h - ch),
        w: cw,
        h: ch,
        screen_w: (cw * s).min(sw),
        screen_h: (ch * s).min(sh),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn close(a: f64, b: f64) -> bool {
        (a - b).abs() < 1e-6
    }

    #[test]
    fn sixteen_nine_loses_an_eighth_top_and_bottom() {
        let c = cut(1920.0, 1080.0, 3440.0, 1440.0, Framing::default());
        assert!(close(c.w, 1920.0));
        assert!(close(c.h, 1920.0 * 1440.0 / 3440.0));
        assert!(close(c.y, (1080.0 - c.h) / 2.0));
        assert!(close(c.y / 1080.0, 0.5 - c.h / 2160.0));
        assert!(close(c.x, 0.0));
        assert!(close(c.screen_w, 3440.0) && close(c.screen_h, 1440.0));
    }

    #[test]
    fn wide_and_portrait_are_centred() {
        let c = cut(5120.0, 1440.0, 3440.0, 1440.0, Framing::default());
        assert!(close(c.h, 1440.0) && close(c.w, 3440.0) && close(c.x, 840.0) && close(c.y, 0.0));
        let p = cut(1080.0, 1920.0, 3440.0, 1440.0, Framing::default());
        assert!(close(p.w, 1080.0) && close(p.y, (1920.0 - p.h) / 2.0));
        let same = cut(3440.0, 1440.0, 3440.0, 1440.0, Framing::default());
        assert_eq!(same, Cut { x: 0.0, y: 0.0, w: 3440.0, h: 1440.0, screen_w: 3440.0, screen_h: 1440.0 });
    }

    #[test]
    fn focus_and_zoom() {
        let top = cut(1920.0, 1080.0, 3440.0, 1440.0, Framing { y: 0.0, ..Default::default() });
        assert!(close(top.y, 0.0));
        let bottom = cut(1920.0, 1080.0, 3440.0, 1440.0, Framing { y: 1.0, ..Default::default() });
        assert!(close(bottom.y + bottom.h, 1080.0));
        let z = cut(3440.0, 1440.0, 3440.0, 1440.0, Framing { zoom: 2.0, x: 1.0, ..Default::default() });
        assert!(close(z.w, 1720.0) && close(z.x, 1720.0) && close(z.y, 360.0));
    }

    #[test]
    fn fit_shows_everything() {
        let f = Framing { mode: Mode::Fit, ..Default::default() };
        let p = cut(1080.0, 1920.0, 3440.0, 1440.0, f);
        assert!(close(p.w, 1080.0) && close(p.h, 1920.0) && close(p.x, 0.0) && close(p.y, 0.0));
        assert!(close(p.screen_h, 1440.0) && close(p.screen_w, 810.0));
        // zoomed in past the screen height: cut again, at the focus
        let z = cut(1080.0, 1920.0, 3440.0, 1440.0, Framing { zoom: 2.0, y: 0.0, ..f });
        assert!(close(z.h, 960.0) && close(z.y, 0.0) && close(z.screen_h, 1440.0));
    }

    #[test]
    fn reads_the_file() {
        let text = "# comment\nmode=fit x=0.2 y=0.9 zoom=1.5 bright=10 tint=FF8800 amount=30 speed=0.5 other=1\t/a b.jpg\nmode=bogus x=7 zoom=0.5 blur=300 sat=-20\t/c.jpg\n";
        let a = read_from(text, Path::new("/a b.jpg"));
        assert_eq!(a.framing, Framing { mode: Mode::Fit, x: 0.2, y: 0.9, zoom: 1.5 });
        assert_eq!(a.look, Look { bright: 10, tint: Some([255, 136, 0]), amount: 30, speed: 0.5, ..Default::default() });
        let c = read_from(text, Path::new("/c.jpg"));
        assert_eq!(c.framing, Framing::default());
        assert_eq!(c.look, Look { sat: -20, ..Default::default() });
        assert_eq!(read_from(text, Path::new("/none.jpg")), Adjust::default());
        assert_eq!(read_from("garbage\n\n", Path::new("/a")), Adjust::default());
        // a tint without an amount is no tint
        assert_eq!(read_from("tint=ff0000\t/t\n", Path::new("/t")).look, Look::default());
    }

    #[test]
    fn writes_the_file_keeping_other_keys() {
        let text = "# comment\nmode=fit x=0.2 y=0.9 zoom=1.5 other=1\t/a b.jpg\nx=0.1\t/c.jpg\n";
        let f = Adjust { framing: Framing { x: 0.25, ..Default::default() }, ..Default::default() };
        let out = write_into(text, Path::new("/a b.jpg"), f);
        assert_eq!(out, "# comment\nx=0.1\t/c.jpg\nmode=fill x=0.250 y=0.500 zoom=1.000 other=1\t/a b.jpg\n");
        assert_eq!(read_from(&out, Path::new("/a b.jpg")), f);
        // centred again: the framing goes, the unknown key stays
        let out = write_into(&out, Path::new("/a b.jpg"), Adjust::default());
        assert!(out.ends_with("other=1\t/a b.jpg\n"), "{out}");
        // a line with nothing left is dropped
        let out = write_into(&out, Path::new("/c.jpg"), Adjust::default());
        assert!(!out.contains("/c.jpg"));
        // the look alone, out-of-range values clamped
        let look = Look { blur: 300, sat: -20, tint: Some([0x8a, 0x5c, 0xff]), amount: 25, speed: 3.0, ..Default::default() };
        let out = write_into("", Path::new("/n.png"), Adjust { look, ..Default::default() });
        assert_eq!(out, "sat=-20 blur=100 tint=8a5cff amount=25 speed=2.00\t/n.png\n");
        assert_eq!(write_into("", Path::new("/n.png"), Adjust::default()), "");
    }

    #[test]
    fn look_pixels() {
        let none = Look::default();
        assert_eq!(none.pixel([12, 200, 99]), [12, 200, 99]);
        // brightness lifts, grey stays grey
        let up = Look { bright: 20, ..Default::default() };
        let g = up.pixel([100, 100, 100]);
        assert!(g[0] > 100 && g[0] == g[1] && g[1] == g[2]);
        // contrast pushes away from the middle
        let c = Look { contrast: 40, ..Default::default() };
        assert!(c.pixel([60, 60, 60])[0] < 60 && c.pixel([200, 200, 200])[0] > 200);
        // no saturation: grey of the same lightness
        let grey = Look { sat: -100, ..Default::default() }.pixel([200, 40, 40]);
        assert_eq!(grey[0], grey[1]);
        assert_eq!(grey[1], grey[2]);
        // a full tint is the tint colour
        let t = Look { tint: Some([10, 20, 30]), amount: 100, ..Default::default() };
        assert_eq!(t.pixel([255, 255, 255]), [10, 20, 30]);
        // hsl round trip
        for p in [[255, 0, 0], [0, 128, 255], [33, 66, 99], [250, 250, 10]] {
            let (h, s, l) = to_hsl([p[0] as f64 / 255.0, p[1] as f64 / 255.0, p[2] as f64 / 255.0]);
            let q = from_hsl(h, s, l);
            for k in 0..3 {
                assert!((q[k] * 255.0 - p[k] as f64).abs() < 0.5);
            }
        }
    }
}
