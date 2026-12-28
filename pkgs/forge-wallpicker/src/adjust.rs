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
//! Keys this module does not know are kept as they are (other settings
//! share the line).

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

const KEYS: [&str; 4] = ["mode", "x", "y", "zoom"];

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

/// The framing of `path` in the text of the file (the last line wins).
pub fn read_from(text: &str, path: &Path) -> Framing {
    let p = path.to_string_lossy();
    text.lines()
        .filter_map(parse_line)
        .filter(|(_, lp)| *lp == p)
        .last()
        .map(|(f, _)| Framing::from_fields(&f))
        .unwrap_or_default()
}

/// The file's text with `path` framed as `framing`: its line updated in
/// place (other keys kept), dropped when nothing is left on it, or added.
pub fn write_into(text: &str, path: &Path, framing: Framing) -> String {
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
    let mut fields = framing.to_fields();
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

pub fn load(wallpaper: &Path) -> Framing {
    read_from(&fs::read_to_string(file()).unwrap_or_default(), &key(wallpaper))
}

pub fn save(wallpaper: &Path, framing: Framing) -> std::io::Result<()> {
    let path = file();
    let old = fs::read_to_string(&path).unwrap_or_default();
    let mut text = write_into(&old, &key(wallpaper), framing);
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
        let text = "# comment\nmode=fit x=0.2 y=0.9 zoom=1.5 bright=1.1\t/a b.jpg\nmode=bogus x=7 zoom=0.5\t/c.jpg\n";
        let f = read_from(text, Path::new("/a b.jpg"));
        assert_eq!(f, Framing { mode: Mode::Fit, x: 0.2, y: 0.9, zoom: 1.5 });
        assert_eq!(read_from(text, Path::new("/c.jpg")), Framing::default());
        assert_eq!(read_from(text, Path::new("/none.jpg")), Framing::default());
        assert_eq!(read_from("garbage\n\n", Path::new("/a")), Framing::default());
    }

    #[test]
    fn writes_the_file_keeping_other_keys() {
        let text = "# comment\nmode=fit x=0.2 y=0.9 zoom=1.5 bright=1.1\t/a b.jpg\nx=0.1\t/c.jpg\n";
        let f = Framing { x: 0.25, ..Default::default() };
        let out = write_into(text, Path::new("/a b.jpg"), f);
        assert_eq!(out, "# comment\nx=0.1\t/c.jpg\nmode=fill x=0.250 y=0.500 zoom=1.000 bright=1.1\t/a b.jpg\n");
        assert_eq!(read_from(&out, Path::new("/a b.jpg")), f);
        // centred again: the framing goes, the other key stays
        let out = write_into(&out, Path::new("/a b.jpg"), Framing::default());
        assert!(out.ends_with("bright=1.1\t/a b.jpg\n"), "{out}");
        // a line with nothing left is dropped
        let out = write_into(&out, Path::new("/c.jpg"), Framing::default());
        assert!(!out.contains("/c.jpg"));
        // new file
        let out = write_into("", Path::new("/n.png"), Framing { zoom: 9.0, ..Default::default() });
        assert_eq!(out, "mode=fill x=0.500 y=0.500 zoom=4.000\t/n.png\n");
        assert_eq!(write_into("", Path::new("/n.png"), Framing::default()), "");
    }
}
