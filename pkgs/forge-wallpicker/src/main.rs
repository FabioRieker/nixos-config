//! forge-wallpicker: the wallpaper picker (SUPER+SHIFT+W).
//!
//! A panel over the desktop with three levels: the categories (Favorites
//! first, then every folder, Animated, the theme's own set, Settings), the
//! wallpapers of one category, and for animated wallpapers a theme step in
//! between. Esc goes back one level and closes from the top.
//!
//!   Enter / click        open a category, apply a wallpaper
//!   Alt+F / the heart    add or remove a favourite
//!   Alt+A / the frame    adjust how the wallpaper sits on the screen
//!   typing               filter;  Esc clears the filter first
//!   Esc / Alt+Left       back
//!
//! Adjust shows the whole picture with the screen's frame over it: drag or
//! arrows move it, scroll or +/- zoom, F fits the whole picture instead
//! (over a blurred copy of itself), R centres again, Enter applies and keeps
//! it (~/.config/forge/wallpaper-adjust, see adjust.rs), Esc leaves it as
//! it was.
//!
//! Applying goes through `forge-wallapply FILE` when it exists, otherwise
//! HyDE's `wallpaper.sh -G -s FILE`, so transitions and colours are handled
//! in one place.
//!
//!   forge-wallpicker              the picker (a second call closes it)
//!   forge-wallpicker --settings   straight to the settings
//!   forge-wallpicker --warm       render missing thumbnails and exit

mod adjust;
mod data;
mod thumbs;

use std::cell::{Cell, RefCell};
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::process::Command;
use std::rc::Rc;
use std::time::{Duration, Instant};

use gtk::prelude::*;
use gtk::{gdk, gio, glib};
use gtk4_layer_shell::{KeyboardMode, Layer, LayerShell};

use data::{Category, Settings, Source, Wallpaper};

const PINK: (f64, f64, f64) = (1.0, 0.36, 0.576); // #ff5c93
const TILE: i32 = 212; // thumbnail size, logical pixels
const GAP: i32 = 20;

const SPEED_ENV: [(&str, &str); 2] = [("GDK_DEBUG", "no-portals"), ("GSK_RENDERER", "cairo")];

thread_local! {
    static APP: RefCell<Option<Rc<App>>> = const { RefCell::new(None) };
}

fn colours_file() -> PathBuf {
    data::config_dir().join("swaync/forge-colors.css")
}

const CSS: &str = r#"
window.wallpicker { background: transparent; }
.panel {
  background-color: alpha(@forge-bg, 0.96);
  border: 1px solid alpha(@forge-fg, 0.14);
  border-radius: 22px;
  box-shadow: 0 18px 40px -12px alpha(black, 0.6);
  margin: 24px;
  padding: 18px 22px 12px 22px;
  color: @forge-fg;
  font-family: "Cantarell";
}
.header { margin-bottom: 14px; }
.crumb { font-size: 20px; color: @forge-fg; }
.back {
  min-width: 34px; min-height: 34px; padding: 0; margin-right: 10px;
  border-radius: 999px; background: alpha(@forge-fg, 0.06); border: none; box-shadow: none;
  color: @forge-fg;
}
.back:hover { background: alpha(@forge-fg, 0.14); }
entry.search, searchentry.search {
  min-width: 280px; min-height: 36px; border-radius: 12px; font-size: 15px;
  background: alpha(@forge-fg, 0.06); color: @forge-fg;
  border: 1px solid alpha(@forge-fg, 0.10); box-shadow: none; outline: none;
}
searchentry.search:focus-within { border-color: alpha(@forge-accent, 0.8); }
scrolledwindow, viewport, flowbox, list { background: transparent; }
flowboxchild { padding: 0; margin: 0; border-radius: 18px; background: transparent; outline: none; }
.tile { padding: 8px; border-radius: 18px; transition: background-color 140ms ease; }
flowboxchild:hover .tile { background-color: alpha(@forge-fg, 0.07); }
flowboxchild:selected .tile { background-color: alpha(@forge-accent, 0.30); }
flowboxchild:selected:hover .tile { background-color: alpha(@forge-accent, 0.38); }
.thumb { border-radius: 12px; background-color: alpha(@forge-fg, 0.06); }
.tile-icon { color: alpha(@forge-fg, 0.75); }
.tile-label { font-size: 15px; margin-top: 8px; color: @forge-fg; }
.tile-count { font-size: 13px; color: alpha(@forge-fg, 0.55); }
button.heart, button.heart:hover, button.heart:active {
  background: none; border: none; box-shadow: none; padding: 0; margin: 6px;
  min-width: 0; min-height: 0; outline: none;
}
.hint { font-size: 13px; color: alpha(@forge-fg, 0.62); margin-top: 10px; }
.empty-title { font-size: 20px; font-weight: 700; color: @forge-fg; margin-top: 14px; }
.empty-text { font-size: 15px; color: alpha(@forge-fg, 0.60); margin-top: 6px; }
list.settings { background: transparent; }
list.settings row {
  border-radius: 12px; padding: 12px 16px; margin: 1px 0; background: transparent; outline: none;
  transition: background-color 140ms ease;
}
list.settings row:hover { background-color: alpha(@forge-fg, 0.07); }
list.settings row:selected { background-color: alpha(@forge-accent, 0.30); }
.setting { font-size: 16px; color: @forge-fg; }
.value { font-size: 16px; color: alpha(@forge-fg, 0.60); }
.check { color: @forge-accent; }
button.frame-btn, button.frame-btn:hover, button.frame-btn:active {
  background: none; border: none; box-shadow: none; padding: 0; margin: 6px;
  min-width: 0; min-height: 0; outline: none; opacity: 0; transition: opacity 140ms ease;
}
flowboxchild:hover button.frame-btn, flowboxchild:selected button.frame-btn { opacity: 1; }
.adjust-bar { margin-top: 12px; }
.frame-view, .frame-view:focus, .frame-view:focus-visible { outline: none; }
.adjust-side { padding: 4px 4px 0 0; }
.look-name { font-size: 14px; color: @forge-fg; margin-top: 10px; }
.look-value { font-size: 14px; color: alpha(@forge-fg, 0.60); margin-top: 10px; }
scale.look { margin: 0; padding: 4px 0; }
scale.look trough { background: alpha(@forge-fg, 0.14); min-height: 4px; border-radius: 99px; }
scale.look highlight { background: @forge-accent; border-radius: 99px; }
scale.look slider { background: @forge-fg; border: none; box-shadow: 0 1px 3px alpha(black, 0.4); }
.swatches { margin-top: 6px; }
button.swatch, button.swatch:hover { background: none; border: none; box-shadow: none; padding: 2px; min-width: 0; min-height: 0; border-radius: 99px; }
button.swatch:hover { background: alpha(@forge-fg, 0.12); }
.adjust-info { font-size: 15px; color: alpha(@forge-fg, 0.65); }
button.action {
  border-radius: 12px; padding: 7px 18px; margin-left: 8px; font-size: 15px;
  background: alpha(@forge-fg, 0.06); color: @forge-fg;
  border: 1px solid alpha(@forge-fg, 0.10); box-shadow: none; outline: none;
}
button.action:hover { background: alpha(@forge-fg, 0.14); }
button.action.primary { background: alpha(@forge-accent, 0.85); color: @forge-accent-fg; border-color: transparent; }
button.action.primary:hover { background: @forge-accent; }
"#;

// ------------------------------------------------------------------ colours

#[derive(Clone, Copy)]
struct Rgb(f64, f64, f64);

fn read_fg() -> Rgb {
    let text = std::fs::read_to_string(colours_file()).unwrap_or_default();
    for line in text.lines() {
        if let Some(rest) = line.trim().strip_prefix("@define-color forge-fg") {
            let nums: Vec<f64> = rest
                .chars()
                .map(|c| if c.is_ascii_digit() || c == '.' { c } else { ' ' })
                .collect::<String>()
                .split_whitespace()
                .filter_map(|n| n.parse().ok())
                .collect();
            if nums.len() >= 3 {
                return Rgb(nums[0] / 255.0, nums[1] / 255.0, nums[2] / 255.0);
            }
        }
    }
    Rgb(0.92, 0.92, 0.94)
}

fn load_css(provider: &gtk::CssProvider) {
    let colours = std::fs::read_to_string(colours_file()).unwrap_or_else(|_| {
        "@define-color forge-bg rgb(30,30,36);\n@define-color forge-fg rgb(230,230,236);\n\
         @define-color forge-accent rgb(140,160,220);\n@define-color forge-accent-fg rgb(20,20,24);\n"
            .into()
    });
    provider.load_from_string(&format!("{colours}\n{CSS}"));
}

// -------------------------------------------------------------------- heart

/// A heart outline in a tile's corner; filled pink when the wallpaper is a
/// favourite. Toggling pops it (1 -> 1.2 -> 1 over 180 ms) and fades the fill.
#[derive(Clone)]
struct Heart {
    button: gtk::Button,
    area: gtk::DrawingArea,
    on: Rc<Cell<bool>>,
    since: Rc<Cell<Option<Instant>>>,
}

fn heart_path(cr: &gtk::cairo::Context, x: f64, y: f64, s: f64) {
    let p = |a: f64, b: f64| (x + a * s, y + b * s);
    let (mx, my) = p(0.5, 0.92);
    cr.move_to(mx, my);
    let c = |cr: &gtk::cairo::Context, a: (f64, f64), b: (f64, f64), d: (f64, f64)| {
        let (a, b, d) = (p(a.0, a.1), p(b.0, b.1), p(d.0, d.1));
        cr.curve_to(a.0, a.1, b.0, b.1, d.0, d.1);
    };
    c(cr, (0.18, 0.70), (0.0, 0.50), (0.0, 0.32));
    c(cr, (0.0, 0.14), (0.14, 0.04), (0.28, 0.04));
    c(cr, (0.40, 0.04), (0.47, 0.12), (0.5, 0.20));
    c(cr, (0.53, 0.12), (0.60, 0.04), (0.72, 0.04));
    c(cr, (0.86, 0.04), (1.0, 0.14), (1.0, 0.32));
    c(cr, (1.0, 0.50), (0.82, 0.70), (0.5, 0.92));
    cr.close_path();
}

impl Heart {
    fn new(on: bool, fg: Rc<Cell<Rgb>>) -> Heart {
        let area = gtk::DrawingArea::builder().content_width(30).content_height(30).build();
        let button = gtk::Button::builder().child(&area).css_classes(["heart"]).focusable(false).build();
        button.set_halign(gtk::Align::End);
        button.set_valign(gtk::Align::Start);
        button.set_tooltip_text(Some("Favourite (Alt+F)"));
        button.set_cursor_from_name(Some("pointer"));
        let h = Heart { button, area, on: Rc::new(Cell::new(on)), since: Rc::new(Cell::new(None)) };
        let (onc, since) = (h.on.clone(), h.since.clone());
        h.area.set_draw_func(move |_, cr, w, hgt| {
            let t = since.get().map(|s| (s.elapsed().as_secs_f64() / 0.18).min(1.0)).unwrap_or(1.0);
            let scale = 1.0 + 0.2 * (t * std::f64::consts::PI).sin();
            let fill = if onc.get() { (t * 1.6).min(1.0) } else { 1.0 - (t * 1.6).min(1.0) };
            let size = 20.0 * scale;
            let (x, y) = ((w as f64 - size) / 2.0, (hgt as f64 - size) / 2.0 + 1.0);
            // a soft shadow keeps the outline visible on bright pictures
            heart_path(cr, x, y + 1.0, size);
            cr.set_source_rgba(0.0, 0.0, 0.0, 0.35);
            cr.set_line_width(3.2);
            let _ = cr.stroke();
            heart_path(cr, x, y, size);
            if fill > 0.0 {
                cr.set_source_rgba(PINK.0, PINK.1, PINK.2, fill);
                let _ = cr.fill_preserve();
            }
            let Rgb(r, g, b) = fg.get();
            let edge = if onc.get() { (PINK.0, PINK.1, PINK.2, 1.0) } else { (r, g, b, 0.85) };
            cr.set_source_rgba(edge.0, edge.1, edge.2, edge.3);
            cr.set_line_width(1.8);
            cr.set_line_join(gtk::cairo::LineJoin::Round);
            let _ = cr.stroke();
        });
        h
    }

    fn set(&self, on: bool) {
        self.on.set(on);
        self.since.set(Some(Instant::now()));
        let since = self.since.clone();
        self.area.add_tick_callback(move |a, _| {
            a.queue_draw();
            match since.get() {
                Some(s) if s.elapsed() < Duration::from_millis(200) => glib::ControlFlow::Continue,
                _ => glib::ControlFlow::Break,
            }
        });
    }
}

/// A small dark circle with a play triangle: an animated wallpaper.
fn play_badge() -> gtk::DrawingArea {
    let a = gtk::DrawingArea::builder().content_width(30).content_height(30).build();
    a.set_halign(gtk::Align::Start);
    a.set_valign(gtk::Align::End);
    a.set_margin_start(8);
    a.set_margin_bottom(8);
    a.set_can_target(false);
    a.set_draw_func(|_, cr, w, h| {
        let (cx, cy, r) = (w as f64 / 2.0, h as f64 / 2.0, 13.0);
        cr.arc(cx, cy, r, 0.0, std::f64::consts::TAU);
        cr.set_source_rgba(0.0, 0.0, 0.0, 0.55);
        let _ = cr.fill();
        cr.move_to(cx - 4.0, cy - 6.0);
        cr.line_to(cx + 6.5, cy);
        cr.line_to(cx - 4.0, cy + 6.0);
        cr.close_path();
        cr.set_source_rgba(1.0, 1.0, 1.0, 0.95);
        let _ = cr.fill();
    });
    a
}

/// A big heart for the empty Favorites tile and screen.
fn heart_art(size: i32, fg: Rgb) -> gtk::DrawingArea {
    let a = gtk::DrawingArea::builder().content_width(size).content_height(size).build();
    a.set_can_target(false);
    a.set_draw_func(move |_, cr, w, h| {
        let s = w.min(h) as f64 * 0.42;
        heart_path(cr, (w as f64 - s) / 2.0, (h as f64 - s) / 2.0, s);
        cr.set_source_rgba(fg.0, fg.1, fg.2, 0.55);
        cr.set_line_width(2.2);
        let _ = cr.stroke();
    });
    a
}

/// A frame-corners mark in a tile's lower corner: opens the framing view.
fn frame_button(fg: Rc<Cell<Rgb>>) -> gtk::Button {
    let area = gtk::DrawingArea::builder().content_width(30).content_height(30).build();
    area.set_draw_func(move |_, cr, w, h| {
        let (cx, cy) = (w as f64 / 2.0, h as f64 / 2.0);
        let corners = |cr: &gtk::cairo::Context, dy: f64| {
            let (a, l) = (8.0, 6.0);
            for (sx, sy) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                cr.move_to(cx + sx * a, cy + sy * (a - l) + dy);
                cr.line_to(cx + sx * a, cy + sy * a + dy);
                cr.line_to(cx + sx * (a - l), cy + sy * a + dy);
            }
        };
        cr.set_line_cap(gtk::cairo::LineCap::Round);
        cr.set_line_join(gtk::cairo::LineJoin::Round);
        corners(cr, 1.0);
        cr.set_source_rgba(0.0, 0.0, 0.0, 0.35);
        cr.set_line_width(3.2);
        let _ = cr.stroke();
        corners(cr, 0.0);
        let Rgb(r, g, b) = fg.get();
        cr.set_source_rgba(r, g, b, 0.9);
        cr.set_line_width(1.8);
        let _ = cr.stroke();
        cr.arc(cx, cy, 1.6, 0.0, std::f64::consts::TAU);
        let _ = cr.fill();
    });
    let button = gtk::Button::builder().child(&area).css_classes(["frame-btn"]).focusable(false).build();
    button.set_halign(gtk::Align::End);
    button.set_valign(gtk::Align::End);
    button.set_tooltip_text(Some("Adjust (Alt+A)"));
    button.set_cursor_from_name(Some("pointer"));
    button
}

// ------------------------------------------------------------------ framing

/// The picture being framed, ready to draw: full size (up to 1600 px) and
/// a tiny copy that, enlarged, is the blurred background of "fit".
struct Preview {
    full: gtk::cairo::ImageSurface,
    blur: gtk::cairo::ImageSurface,
    w: f64,
    h: f64,
    soft: RefCell<Option<(f64, gtk::cairo::ImageSurface)>>,
}

fn surface_from(w: usize, h: usize, rgba: &[u8]) -> Option<gtk::cairo::ImageSurface> {
    let mut s = gtk::cairo::ImageSurface::create(gtk::cairo::Format::ARgb32, w as i32, h as i32).ok()?;
    let stride = s.stride() as usize;
    {
        let mut d = s.data().ok()?;
        for y in 0..h {
            for x in 0..w {
                let (i, o) = ((y * w + x) * 4, y * stride + x * 4);
                let a = rgba[i + 3] as u32;
                let pm = |c: u8| ((c as u32 * a + 127) / 255) as u8;
                // cairo's ARGB32 is B, G, R, A in memory here (little endian)
                d[o] = pm(rgba[i + 2]);
                d[o + 1] = pm(rgba[i + 1]);
                d[o + 2] = pm(rgba[i]);
                d[o + 3] = a as u8;
            }
        }
    }
    s.mark_dirty();
    Some(s)
}

/// The picture with a look's colours (not its blur) applied, through a
/// table per colour for brightness and contrast.
fn with_look(rgba: &[u8], look: &adjust::Look) -> Vec<u8> {
    if (look.bright, look.contrast, look.sat, look.amount) == (0, 0, 0, 0) {
        return rgba.to_vec();
    }
    let mut out = rgba.to_vec();
    for px in out.chunks_exact_mut(4) {
        let [r, g, b] = look.pixel([px[0], px[1], px[2]]);
        px[0] = r;
        px[1] = g;
        px[2] = b;
    }
    out
}

impl Preview {
    fn new(w: usize, h: usize, rgba: &[u8]) -> Option<Preview> {
        let full = surface_from(w, h, rgba)?;
        let (bw, bh) = (48.0, (48.0 * h as f64 / w as f64).round().max(1.0));
        let blur = gtk::cairo::ImageSurface::create(gtk::cairo::Format::ARgb32, bw as i32, bh as i32).ok()?;
        {
            let cr = gtk::cairo::Context::new(&blur).ok()?;
            cr.scale(bw / w as f64, bh / h as f64);
            cr.set_source_surface(&full, 0.0, 0.0).ok()?;
            cr.source().set_filter(gtk::cairo::Filter::Good);
            cr.paint().ok()?;
        }
        Some(Preview { full, blur, w: w as f64, h: h as f64, soft: RefCell::new(None) })
    }

    /// The picture blurred by about `sigma` of its own pixels: drawn small,
    /// then enlarged smoothly (kept for the next frame).
    fn softened(&self, sigma: f64) -> Option<(gtk::cairo::ImageSurface, f64)> {
        let d = (sigma * 1.6).clamp(1.0, 96.0).round();
        if let Some((k, s)) = self.soft.borrow().as_ref() {
            if *k == d {
                return Some((s.clone(), d));
            }
        }
        let (w, h) = ((self.w / d).ceil().max(1.0), (self.h / d).ceil().max(1.0));
        let s = gtk::cairo::ImageSurface::create(gtk::cairo::Format::ARgb32, w as i32, h as i32).ok()?;
        {
            let cr = gtk::cairo::Context::new(&s).ok()?;
            cr.scale(1.0 / d, 1.0 / d);
            cr.set_source_surface(&self.full, 0.0, 0.0).ok()?;
            cr.source().set_filter(gtk::cairo::Filter::Good);
            cr.paint().ok()?;
        }
        *self.soft.borrow_mut() = Some((d, s.clone()));
        Some((s, d))
    }
}

/// The look's sliders: key, title, range and step.
const LOOK_CONTROLS: [(&str, &str, f64, f64, f64); 6] = [
    ("bright", "Brightness", -100.0, 100.0, 1.0),
    ("contrast", "Contrast", -100.0, 100.0, 1.0),
    ("sat", "Saturation", -100.0, 100.0, 1.0),
    ("blur", "Blur", 0.0, 100.0, 1.0),
    ("amount", "Tint strength", 0.0, 100.0, 1.0),
    ("speed", "Speed", 0.25, 2.0, 0.05),
];

/// Colours offered for the tint.
const TINTS: [[u8; 3]; 6] = [
    [0xff, 0x9a, 0x3c],
    [0xff, 0x5c, 0x93],
    [0x8a, 0x5c, 0xff],
    [0x3c, 0x8c, 0xff],
    [0x2e, 0xc4, 0xb6],
    [0x10, 0x10, 0x18],
];

fn look_value(l: &adjust::Look, k: &str) -> f64 {
    match k {
        "bright" => l.bright as f64,
        "contrast" => l.contrast as f64,
        "sat" => l.sat as f64,
        "blur" => l.blur as f64,
        "amount" => l.amount as f64,
        _ => l.speed,
    }
}

fn look_with(l: adjust::Look, k: &str, v: f64) -> adjust::Look {
    let i = v.round() as i32;
    match k {
        "bright" => adjust::Look { bright: i, ..l },
        "contrast" => adjust::Look { contrast: i, ..l },
        "sat" => adjust::Look { sat: i, ..l },
        "blur" => adjust::Look { blur: i, ..l },
        // a strength with no colour picked takes the first one
        "amount" => adjust::Look { amount: i, tint: l.tint.or(Some(TINTS[0])), ..l },
        _ => adjust::Look { speed: (v * 20.0).round() / 20.0, ..l },
    }
}

fn look_text(k: &str, v: f64) -> String {
    match k {
        "speed" => format!("{v:.2}\u{00D7}"),
        "blur" | "amount" => format!("{v:.0}"),
        _ if v > 0.0 => format!("+{v:.0}"),
        _ => format!("{v:.0}"),
    }
}

/// A round colour swatch (none: a crossed-out circle).
fn swatch(c: Option<[u8; 3]>, fg: Rc<Cell<Rgb>>) -> gtk::Button {
    let area = gtk::DrawingArea::builder().content_width(24).content_height(24).build();
    area.set_draw_func(move |_, cr, w, h| {
        let (cx, cy, r) = (w as f64 / 2.0, h as f64 / 2.0, 10.0);
        cr.arc(cx, cy, r, 0.0, std::f64::consts::TAU);
        let Rgb(fr, fgc, fb) = fg.get();
        match c {
            Some([r8, g8, b8]) => {
                cr.set_source_rgb(r8 as f64 / 255.0, g8 as f64 / 255.0, b8 as f64 / 255.0);
                let _ = cr.fill_preserve();
                cr.set_source_rgba(fr, fgc, fb, 0.35);
            }
            None => {
                cr.set_source_rgba(fr, fgc, fb, 0.6);
                cr.move_to(cx - r * 0.7, cy + r * 0.7);
                cr.line_to(cx + r * 0.7, cy - r * 0.7);
            }
        }
        cr.set_line_width(1.5);
        let _ = cr.stroke();
    });
    let b = gtk::Button::builder().child(&area).css_classes(["swatch"]).focusable(false).build();
    b.set_cursor_from_name(Some("pointer"));
    b
}

/// The framing view's state: the wallpaper, its framing as it is being
/// changed, and how far the picture moves per unit of x and y on screen
/// (worked out while drawing, used by dragging).
struct Adjuster {
    wallpaper: Wallpaper,
    framing: Cell<adjust::Framing>,
    look: Cell<adjust::Look>,
    /// the picture as read, before the look
    source: RefCell<Option<(usize, usize, Vec<u8>)>>,
    redo: Cell<bool>,
    /// the look's controls, set again on Reset
    controls: RefCell<Vec<(&'static str, gtk::Scale, gtk::Label)>>,
    drag_from: Cell<adjust::Framing>,
    per_unit: Cell<(f64, f64)>,
    preview: RefCell<Option<Preview>>,
    area: gtk::DrawingArea,
    info: gtk::Label,
    mode: gtk::Button,
    screen: (f64, f64),
}

impl Adjuster {
    fn set(&self, f: adjust::Framing) {
        let f = f.clamped();
        self.framing.set(f);
        let (name, other) = match f.mode {
            adjust::Mode::Fill => ("Fill the screen", "Fit"),
            adjust::Mode::Fit => ("Whole picture", "Fill"),
        };
        if self.preview.borrow().is_some() {
            self.info.set_text(&format!("{name}  \u{00B7}  {:.0} %", f.zoom * 100.0));
        }
        self.mode.set_label(other);
        self.area.queue_draw();
    }

    /// A new look: the colours are worked out again once the main loop is
    /// idle (a slider being dragged sends many values).
    fn set_look(self: &Rc<Self>, l: adjust::Look) {
        let l = adjust::Look { tint: l.tint, ..l };
        let old = self.look.replace(l);
        for (k, scale, value) in self.controls.borrow().iter() {
            let v = look_value(&l, k);
            if (scale.value() - v).abs() > 1e-9 {
                scale.set_value(v);
            }
            value.set_text(&look_text(k, v));
        }
        let colours = |l: &adjust::Look| (l.bright, l.contrast, l.sat, l.tint, l.amount);
        if colours(&old) != colours(&l) && !self.redo.replace(true) {
            let me = Rc::downgrade(self);
            glib::idle_add_local_once(move || {
                if let Some(a) = me.upgrade() {
                    a.redo.set(false);
                    a.rebuild();
                }
            });
        }
        self.area.queue_draw();
    }

    fn rebuild(&self) {
        let p = self.source.borrow().as_ref().and_then(|(w, h, px)| Preview::new(*w, *h, &with_look(px, &self.look.get())));
        if let Some(p) = p {
            *self.preview.borrow_mut() = Some(p);
            self.area.queue_draw();
        }
    }

    fn step(&self, dx: f64, dy: f64) {
        let f = self.framing.get();
        self.set(adjust::Framing { x: f.x + dx, y: f.y + dy, ..f });
    }

    fn zoom(&self, by: f64) {
        let f = self.framing.get();
        self.set(adjust::Framing { zoom: f.zoom * by, ..f });
    }

    fn toggle_mode(&self) {
        let f = self.framing.get();
        let mode = if f.mode == adjust::Mode::Fill { adjust::Mode::Fit } else { adjust::Mode::Fill };
        self.set(adjust::Framing { mode, ..f });
    }

    fn outline(cr: &gtk::cairo::Context, x: f64, y: f64, w: f64, h: f64, fg: Rgb) {
        cr.rectangle(x - 0.5, y + 0.5, w + 1.0, h + 1.0);
        cr.set_source_rgba(0.0, 0.0, 0.0, 0.45);
        cr.set_line_width(3.0);
        let _ = cr.stroke();
        cr.rectangle(x, y, w, h);
        cr.set_source_rgba(fg.0, fg.1, fg.2, 0.95);
        cr.set_line_width(2.0);
        let _ = cr.stroke();
        // thirds, faint, to place a subject
        cr.set_source_rgba(fg.0, fg.1, fg.2, 0.22);
        cr.set_line_width(1.0);
        for i in 1..3 {
            let t = i as f64 / 3.0;
            cr.move_to(x + w * t, y);
            cr.line_to(x + w * t, y + h);
            cr.move_to(x, y + h * t);
            cr.line_to(x + w, y + h * t);
        }
        let _ = cr.stroke();
    }

    fn paint(cr: &gtk::cairo::Context, s: &gtk::cairo::ImageSurface, x: f64, y: f64, k: f64, filter: gtk::cairo::Filter) {
        cr.save().ok();
        cr.translate(x, y);
        cr.scale(k, k);
        if cr.set_source_surface(s, 0.0, 0.0).is_ok() {
            cr.source().set_filter(filter);
            let _ = cr.paint();
        }
        cr.restore().ok();
    }

    /// Fill: the whole picture, dimmed, with the screen's part bright and
    /// framed. Fit: the screen, with the picture over its blurred copy.
    fn draw(&self, cr: &gtk::cairo::Context, aw: f64, ah: f64, fg: Rgb) {
        let preview = self.preview.borrow();
        let Some(p) = preview.as_ref() else { return };
        let f = self.framing.get();
        let (sw, sh) = self.screen;
        let c = adjust::cut(p.w, p.h, sw, sh, f);
        let m = 6.0;
        let good = gtk::cairo::Filter::Good;
        // the blur, in the picture's own pixels (0.3 screen pixels a step)
        let blur = self.look.get().blur as f64 * 0.3 * c.w / c.screen_w.max(1.0);
        let soft = if blur > 0.3 { p.softened(blur) } else { None };
        let picture = |cr: &gtk::cairo::Context, x: f64, y: f64, k: f64| match &soft {
            Some((s, d)) => Self::paint(cr, s, x, y, k * d, gtk::cairo::Filter::Bilinear),
            None => Self::paint(cr, &p.full, x, y, k, good),
        };
        match f.mode {
            adjust::Mode::Fill => {
                let k = ((aw - 2.0 * m) / p.w).min((ah - 2.0 * m) / p.h);
                let (ox, oy) = ((aw - p.w * k) / 2.0, (ah - p.h * k) / 2.0);
                picture(cr, ox, oy, k);
                cr.rectangle(ox, oy, p.w * k, p.h * k);
                cr.set_source_rgba(0.0, 0.0, 0.0, 0.62);
                let _ = cr.fill();
                let (fx, fy, fw, fh) = (ox + c.x * k, oy + c.y * k, c.w * k, c.h * k);
                cr.save().ok();
                cr.rectangle(fx, fy, fw, fh);
                cr.clip();
                picture(cr, ox, oy, k);
                cr.restore().ok();
                Self::outline(cr, fx, fy, fw, fh, fg);
                // dragging the frame: it follows the pointer
                self.per_unit.set(((p.w - c.w) * k, (p.h - c.h) * k));
            }
            adjust::Mode::Fit => {
                let k = ((aw - 2.0 * m) / sw).min((ah - 2.0 * m) / sh);
                let (fw, fh) = (sw * k, sh * k);
                let (fx, fy) = ((aw - fw) / 2.0, (ah - fh) / 2.0);
                cr.save().ok();
                cr.rectangle(fx, fy, fw, fh);
                cr.clip();
                let (bw, bh) = (p.blur.width() as f64, p.blur.height() as f64);
                let bs = (fw / bw).max(fh / bh);
                Self::paint(cr, &p.blur, fx + (fw - bw * bs) / 2.0, fy + (fh - bh * bs) / 2.0, bs, gtk::cairo::Filter::Bilinear);
                cr.set_source_rgba(0.0, 0.0, 0.0, 0.3);
                let _ = cr.paint();
                let (dw, dh) = (c.screen_w * k, c.screen_h * k);
                let (dx, dy) = (fx + (fw - dw) / 2.0, fy + (fh - dh) / 2.0);
                let s = dw / c.w;
                cr.rectangle(dx, dy, dw, dh);
                cr.clip();
                picture(cr, dx - c.x * s, dy - c.y * s, s);
                cr.restore().ok();
                Self::outline(cr, fx, fy, fw, fh, fg);
                // dragging the picture inside the frame: the other way round
                self.per_unit.set((-(p.w - c.w) * s, -(p.h - c.h) * s));
            }
        }
    }
}

// -------------------------------------------------------------- navigation

#[derive(Clone)]
enum Screen {
    Home,
    Grid(Category),
    Animated,
    Settings,
    Choice(&'static str),
    Adjust(Wallpaper),
}

struct Tile {
    child: gtk::FlowBoxChild,
    text: String,
    action: Action,
    heart: Option<Heart>,
}

#[derive(Clone)]
enum Action {
    Open(Screen),
    Apply(Wallpaper),
}

struct App {
    window: gtk::ApplicationWindow,
    back: gtk::Button,
    crumb: gtk::Label,
    search: gtk::SearchEntry,
    content: gtk::Stack,
    hint: gtk::Label,
    stack: RefCell<Vec<Screen>>,
    tiles: RefCell<Vec<Tile>>,
    flow: RefCell<Option<gtk::FlowBox>>,
    list: RefCell<Option<gtk::ListBox>>,
    pictures: RefCell<HashMap<u64, glib::WeakRef<gtk::Picture>>>,
    next_id: Cell<u64>,
    pool: thumbs::Pool,
    favourites: RefCell<HashSet<PathBuf>>,
    fg: Rc<Cell<Rgb>>,
    settings: Settings,
    cols: i32,
    /// the screen's size, for the framing view
    screen: (f64, f64),
    adjuster: RefCell<Option<Rc<Adjuster>>>,
    /// what the animated wallpaper costs now (settings page)
    perf: RefCell<Option<String>>,
    measuring: Cell<bool>,
    t0: Instant,
}

/// The text a wallpaper's tile is found by (and filtered on).
fn tile_text(w: &Wallpaper) -> String {
    format!("{} {}", w.name, w.path.display())
}

fn crumb_markup(parts: &[String]) -> String {
    let mut s = String::new();
    for (i, p) in parts.iter().enumerate() {
        let p = glib::markup_escape_text(p);
        if i + 1 == parts.len() {
            s += &format!("<b>{p}</b>");
        } else {
            s += &format!("<span alpha=\"60%\">{p}  \u{203A}  </span>");
        }
    }
    s
}

impl App {
    fn current(&self) -> Screen {
        self.stack.borrow().last().cloned().unwrap_or(Screen::Home)
    }

    fn go(self: &Rc<Self>, s: Screen) {
        self.stack.borrow_mut().push(s);
        self.show();
    }

    fn back(self: &Rc<Self>) {
        if !self.search.text().is_empty() {
            self.search.set_text("");
            return;
        }
        let depth = self.stack.borrow().len();
        if depth <= 1 {
            self.window.close();
            return;
        }
        let left = self.stack.borrow_mut().pop();
        self.show();
        // put the selection back on the tile that was opened
        if let Some(Screen::Grid(c)) = left {
            self.select_by_text(&c.label);
        } else if let Some(Screen::Animated) = left {
            self.select_by_text("Animated");
        } else if let Some(Screen::Adjust(w)) = left {
            self.select_by_text(&tile_text(&w));
        } else if let Some(Screen::Settings) = left {
            self.select_by_text("Settings");
        } else if let Some(Screen::Choice(k)) = left {
            let idx = self.settings_rows().iter().position(|(key, _)| *key == k).unwrap_or(0) as i32;
            if let Some(list) = self.list.borrow().as_ref() {
                if let Some(r) = list.row_at_index(idx) {
                    list.select_row(Some(&r));
                    r.grab_focus();
                }
            }
        }
    }

    fn select_by_text(&self, text: &str) {
        if let (Some(flow), Some(t)) =
            (self.flow.borrow().as_ref(), self.tiles.borrow().iter().find(|t| t.text == text))
        {
            flow.select_child(&t.child);
            t.child.grab_focus();
        }
    }

    fn crumbs(&self) -> Vec<String> {
        let mut v = vec!["Wallpapers".to_string()];
        for s in self.stack.borrow().iter() {
            match s {
                Screen::Home => {}
                Screen::Grid(c) => v.push(c.label.clone()),
                Screen::Animated => v.push("Animated".into()),
                Screen::Settings => v.push("Settings".into()),
                Screen::Choice(k) => v.push(choice_title(k).into()),
                Screen::Adjust(w) => v.push(format!("Adjust {}", w.name)),
            }
        }
        v
    }

    fn show(self: &Rc<Self>) {
        let screen = self.current();
        let generation = self.pool.next_generation();
        self.pictures.borrow_mut().clear();
        self.tiles.borrow_mut().clear();
        *self.flow.borrow_mut() = None;
        *self.list.borrow_mut() = None;
        *self.adjuster.borrow_mut() = None;
        self.search.set_text("");
        self.crumb.set_markup(&crumb_markup(&self.crumbs()));
        self.back.set_visible(self.stack.borrow().len() > 1);
        let list_screen = matches!(screen, Screen::Settings | Screen::Choice(_) | Screen::Adjust(_));
        self.search.set_visible(!list_screen);
        let hint = match &screen {
            Screen::Home => "Enter open  \u{00B7}  type to search  \u{00B7}  Esc close",
            Screen::Animated => "Enter open  \u{00B7}  type to search  \u{00B7}  Esc back",
            Screen::Grid(_) => "Enter apply  \u{00B7}  Alt+F favourite  \u{00B7}  Alt+A adjust  \u{00B7}  type to search  \u{00B7}  Esc back",
            Screen::Adjust(_) => "Drag or arrows move  \u{00B7}  scroll or +/\u{2212} zoom  \u{00B7}  F fit or fill  \u{00B7}  R centre  \u{00B7}  sliders: the look  \u{00B7}  Enter apply  \u{00B7}  Esc back",
            Screen::Settings => "Enter change  \u{00B7}  Esc back",
            Screen::Choice(_) => "Enter choose  \u{00B7}  Esc back",
        };
        self.hint.set_text(hint);

        let page: gtk::Widget = match screen {
            Screen::Home => self.home_page(generation),
            Screen::Animated => {
                let covers = data::read_covers();
                let tiles: Vec<(Category, Option<PathBuf>)> = data::animated_themes()
                    .into_iter()
                    .map(|c| {
                        let p = cover_of(&c, &covers);
                        (c, p)
                    })
                    .collect();
                self.category_grid(tiles, generation, true)
            }
            Screen::Grid(c) => self.wallpaper_grid(&c, generation),
            Screen::Settings => self.settings_page(),
            Screen::Choice(k) => self.choice_page(k),
            Screen::Adjust(w) => self.adjust_page(&w),
        };
        let old = self.content.child_by_name("page");
        if let Some(old) = old {
            self.content.remove(&old);
        }
        self.content.add_named(&page, Some("page"));
        self.content.set_visible_child_name("page");
        self.focus_first();
    }

    /// Arrow keys over the grid (GtkFlowBox only starts its own keyboard
    /// cursor after a Tab, so the picker moves the selection itself).
    fn step(&self, key: gdk::Key) {
        let Some(flow) = self.flow.borrow().clone() else { return };
        let shown: Vec<gtk::FlowBoxChild> =
            self.tiles.borrow().iter().map(|t| t.child.clone()).filter(|c| c.is_child_visible()).collect();
        if shown.is_empty() {
            return;
        }
        let cur = flow
            .selected_children()
            .first()
            .and_then(|c| shown.iter().position(|x| x == c))
            .unwrap_or(0) as i32;
        let cols = self.cols;
        let last = shown.len() as i32 - 1;
        let next = match key {
            gdk::Key::Left => cur - 1,
            gdk::Key::Right => cur + 1,
            gdk::Key::Up => cur - cols,
            gdk::Key::Down => (cur + cols).min(last.max(cur)),
            gdk::Key::Home => 0,
            _ => last,
        };
        if next < 0 || next > last {
            return;
        }
        let c = &shown[next as usize];
        flow.select_child(c);
        c.grab_focus();
    }

    fn focus_first(&self) {
        // the framing view takes the keys itself: with nothing focused the
        // keyboard went nowhere once its sliders were on the page
        if let Some(a) = self.adjuster.borrow().as_ref() {
            a.area.grab_focus();
            return;
        }
        if let Some(flow) = self.flow.borrow().as_ref() {
            if let Some(c) = flow.child_at_index(0) {
                flow.select_child(&c);
                c.grab_focus();
            }
        } else if let Some(list) = self.list.borrow().as_ref() {
            if let Some(r) = list.row_at_index(0) {
                list.select_row(Some(&r));
                r.grab_focus();
            }
        }
    }

    fn picture(&self, picture: Option<&PathBuf>, generation: u64) -> gtk::Picture {
        let pic = gtk::Picture::builder()
            .content_fit(gtk::ContentFit::Cover)
            .width_request(TILE)
            .height_request(TILE)
            .can_shrink(true)
            .css_classes(["thumb"])
            .build();
        pic.set_overflow(gtk::Overflow::Hidden);
        if let Some(p) = picture {
            let id = self.next_id.get() + 1;
            self.next_id.set(id);
            self.pictures.borrow_mut().insert(id, pic.downgrade());
            self.pool.request(thumbs::Job { id, generation, picture: p.clone() });
        }
        pic
    }

    fn new_flow(self: &Rc<Self>) -> gtk::FlowBox {
        let flow = gtk::FlowBox::builder()
            .homogeneous(true)
            .selection_mode(gtk::SelectionMode::Single)
            .activate_on_single_click(true)
            .min_children_per_line(self.cols as u32)
            .max_children_per_line(self.cols as u32)
            .column_spacing(GAP as u32)
            .row_spacing(GAP as u32)
            .halign(gtk::Align::Center)
            .valign(gtk::Align::Start)
            .build();
        let me = Rc::downgrade(self);
        flow.connect_child_activated(move |_, child| {
            let Some(me) = me.upgrade() else { return };
            let action = me.tiles.borrow().iter().find(|t| &t.child == child).map(|t| t.action.clone());
            match action {
                Some(Action::Open(s)) => me.go(s),
                Some(Action::Apply(w)) => me.apply(&w),
                None => {}
            }
        });
        let me = Rc::downgrade(self);
        flow.set_filter_func(move |child| {
            let Some(me) = me.upgrade() else { return true };
            let q = me.search.text().to_lowercase();
            if q.is_empty() {
                return true;
            }
            let keep = me.tiles
                .borrow()
                .iter()
                .find(|t| &t.child == child)
                .map(|t| t.text.to_lowercase().contains(&q))
                .unwrap_or(true);
            keep
        });
        *self.flow.borrow_mut() = Some(flow.clone());
        flow
    }

    fn scrolled(&self, child: &impl IsA<gtk::Widget>) -> gtk::Widget {
        let sw = gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::Never)
            .vscrollbar_policy(gtk::PolicyType::Automatic)
            .vexpand(true)
            .child(child)
            .build();
        // the grid with nothing matching the filter
        let empty = empty_state(None, "No wallpapers match", "Try another word, or Esc to clear the search.");
        let stack = gtk::Stack::new();
        stack.add_named(&sw, Some("grid"));
        stack.add_named(&empty, Some("empty"));
        stack.upcast()
    }

    fn tile_box(&self, art: &gtk::Widget, label: Option<(&str, String)>) -> (gtk::Box, gtk::Overlay) {
        let overlay = gtk::Overlay::builder().child(art).build();
        let b = gtk::Box::new(gtk::Orientation::Vertical, 0);
        b.add_css_class("tile");
        b.append(&overlay);
        if let Some((name, count)) = label {
            let l = gtk::Label::builder().label(name).css_classes(["tile-label"]).ellipsize(gtk::pango::EllipsizeMode::End).max_width_chars(20).build();
            let c = gtk::Label::builder().label(count).css_classes(["tile-count"]).build();
            b.append(&l);
            b.append(&c);
        }
        (b, overlay)
    }

    fn add_tile(&self, flow: &gtk::FlowBox, b: &gtk::Box, text: String, action: Action, heart: Option<Heart>) {
        let child = gtk::FlowBoxChild::new();
        child.set_child(Some(b));
        child.set_cursor_from_name(Some("pointer"));
        flow.append(&child);
        self.tiles.borrow_mut().push(Tile { child, text, action, heart });
    }

    fn home_page(self: &Rc<Self>, generation: u64) -> gtk::Widget {
        let flow = self.new_flow();
        let cats = data::categories();
        let covers = data::read_covers();
        for c in cats {
            let count = match c.items.len() {
                0 => "Empty".to_string(),
                1 => "1 wallpaper".to_string(),
                n => format!("{n} wallpapers"),
            };
            let art: gtk::Widget = if matches!(c.source, Source::Favorites) && c.items.is_empty() {
                let f = gtk::Box::builder().width_request(TILE).height_request(TILE).css_classes(["thumb"]).build();
                let h = heart_art(TILE, self.fg.get());
                h.set_hexpand(true);
                f.append(&h);
                f.upcast()
            } else {
                self.picture(cover_of(&c, &covers).as_ref(), generation).upcast()
            };
            let (b, _) = self.tile_box(&art, Some((&c.label, count)));
            self.add_tile(&flow, &b, c.label.clone(), Action::Open(Screen::Grid(c)), None);
        }
        let themes = data::animated_themes();
        if !themes.is_empty() {
            let n: usize = themes.iter().map(|t| t.items.iter().filter(|w| w.video).count()).sum();
            let pic = self.picture(themes.first().and_then(|t| cover_of(t, &covers)).as_ref(), generation);
            let (b, overlay) = self.tile_box(pic.upcast_ref(), Some(("Animated", format!("{n} wallpapers"))));
            overlay.add_overlay(&play_badge());
            self.add_tile(&flow, &b, "Animated".into(), Action::Open(Screen::Animated), None);
        }
        let gear = gtk::Image::builder().icon_name("emblem-system-symbolic").pixel_size(72).css_classes(["tile-icon"]).build();
        let frame = gtk::Box::builder().width_request(TILE).height_request(TILE).css_classes(["thumb"]).build();
        gear.set_hexpand(true);
        frame.append(&gear);
        let (b, _) = self.tile_box(frame.upcast_ref(), Some(("Settings", "Slideshow, transitions".into())));
        self.add_tile(&flow, &b, "Settings".into(), Action::Open(Screen::Settings), None);
        self.scrolled(&flow)
    }

    fn category_grid(self: &Rc<Self>, cats: Vec<(Category, Option<PathBuf>)>, generation: u64, play: bool) -> gtk::Widget {
        let flow = self.new_flow();
        for (c, p) in cats {
            let n = c.items.iter().filter(|w| w.video || !play).count();
            let pic = self.picture(p.as_ref(), generation);
            let (b, overlay) = self.tile_box(pic.upcast_ref(), Some((&c.label, format!("{n} wallpapers"))));
            if play {
                overlay.add_overlay(&play_badge());
            }
            self.add_tile(&flow, &b, c.label.clone(), Action::Open(Screen::Grid(c)), None);
        }
        self.scrolled(&flow)
    }

    fn wallpaper_grid(self: &Rc<Self>, c: &Category, generation: u64) -> gtk::Widget {
        // favourites can change while browsing: read them again
        let c = match c.source {
            Source::Favorites => data::categories().into_iter().next().unwrap_or_else(|| c.clone()),
            _ => c.clone(),
        };
        if c.items.is_empty() {
            *self.flow.borrow_mut() = None;
            return empty_state(
                Some(self.fg.get()),
                "No favourites yet",
                "Hover a wallpaper and click its heart, or select it and press Alt+F.",
            );
        }
        let flow = self.new_flow();
        let favs = self.favourites.borrow().clone();
        for w in &c.items {
            let pic = self.picture(Some(&w.picture), generation);
            let (b, overlay) = self.tile_box(pic.upcast_ref(), None);
            if w.video {
                overlay.add_overlay(&play_badge());
            }
            let heart = Heart::new(data::is_favourite(&favs, w), self.fg.clone());
            overlay.add_overlay(&heart.button);
            let frame = frame_button(self.fg.clone());
            overlay.add_overlay(&frame);
            let me = Rc::downgrade(self);
            let wc = w.clone();
            frame.connect_clicked(move |_| {
                if let Some(me) = me.upgrade() {
                    me.go(Screen::Adjust(wc.clone()));
                }
            });
            let me = Rc::downgrade(self);
            let (wc, hc) = (w.clone(), heart.clone());
            heart.button.connect_clicked(move |_| {
                if let Some(me) = me.upgrade() {
                    me.toggle(&wc, &hc);
                }
            });
            self.add_tile(&flow, &b, tile_text(w), Action::Apply(w.clone()), Some(heart));
        }
        self.scrolled(&flow)
    }

    fn toggle(&self, w: &Wallpaper, heart: &Heart) {
        match data::toggle_favourite(w) {
            Ok(on) => {
                heart.set(on);
                *self.favourites.borrow_mut() = data::favourite_set();
            }
            Err(e) => eprintln!("forge-wallpicker: favourite: {e}"),
        }
    }

    fn toggle_selected(&self) {
        let Some(flow) = self.flow.borrow().clone() else { return };
        let sel = flow.selected_children();
        let Some(child) = sel.first() else { return };
        let found = self.tiles.borrow().iter().find(|t| &t.child == child).and_then(|t| match (&t.action, &t.heart) {
            (Action::Apply(w), Some(h)) => Some((w.clone(), h.clone())),
            _ => None,
        });
        if let Some((w, h)) = found {
            self.toggle(&w, &h);
        }
    }

    fn adjust_selected(self: &Rc<Self>) {
        let Some(flow) = self.flow.borrow().clone() else { return };
        let sel = flow.selected_children();
        let Some(child) = sel.first() else { return };
        let found = self.tiles.borrow().iter().find(|t| &t.child == child).and_then(|t| match &t.action {
            Action::Apply(w) => Some(w.clone()),
            _ => None,
        });
        if let Some(w) = found {
            self.go(Screen::Adjust(w));
        }
    }

    fn apply(&self, w: &Wallpaper) {
        let path = w.path.to_string_lossy().into_owned();
        let mut cmd = if glib::find_program_in_path("forge-wallapply").is_some() {
            let mut c = Command::new("forge-wallapply");
            c.arg(&path);
            c
        } else {
            let mut c = Command::new("hyde-shell");
            c.args(["wallpaper.sh", "-G", "-s", &path]);
            c
        };
        if std::env::var_os("FORGE_WALLPICKER_DRY").is_some() {
            println!("apply {path}");
        } else if let Err(e) = cmd.spawn() {
            eprintln!("forge-wallpicker: {e}");
        }
        self.window.close();
    }

    // ----------------------------------------------------------- framing

    fn adjust_page(self: &Rc<Self>, w: &Wallpaper) -> gtk::Widget {
        let area = gtk::DrawingArea::builder().hexpand(true).vexpand(true).focusable(true).css_classes(["frame-view"]).build();
        area.set_cursor_from_name(Some("grab"));
        let info = gtk::Label::builder().label("Loading\u{2026}").css_classes(["adjust-info"]).xalign(0.0).hexpand(true).build();
        let button = |label: &str, tip: &str| {
            let b = gtk::Button::builder().label(label).css_classes(["action"]).focusable(false).tooltip_text(tip).build();
            b.set_cursor_from_name(Some("pointer"));
            b
        };
        let centre = button("Centre", "Centred, no zoom (R)");
        let mode = button("Fit", "Fit the whole picture or fill the screen (F)");
        let reset = button("Reset", "Back to how the wallpaper comes: centred, no changes");
        let apply = button("Apply", "Apply and keep these settings (Enter)");
        apply.add_css_class("primary");
        let bar = gtk::Box::new(gtk::Orientation::Horizontal, 0);
        bar.add_css_class("adjust-bar");
        bar.append(&info);
        bar.append(&reset);
        bar.append(&centre);
        bar.append(&mode);
        bar.append(&apply);

        // the look: sliders and the tint's colours, beside the picture
        let side = gtk::Box::new(gtk::Orientation::Vertical, 0);
        side.add_css_class("adjust-side");
        side.set_width_request(280);
        // (the sliders would otherwise widen it at the picture's expense)
        side.set_hexpand(false);
        let saved = adjust::load(&w.path);
        let a = Rc::new(Adjuster {
            wallpaper: w.clone(),
            framing: Cell::new(saved.framing),
            look: Cell::new(saved.look),
            source: RefCell::new(None),
            redo: Cell::new(false),
            controls: RefCell::new(vec![]),
            drag_from: Cell::new(adjust::Framing::default()),
            per_unit: Cell::new((0.0, 0.0)),
            preview: RefCell::new(None),
            area: area.clone(),
            info,
            mode: mode.clone(),
            screen: self.screen,
        });
        for (k, title, lo, hi, step) in LOOK_CONTROLS {
            if k == "speed" && !w.video {
                continue;
            }
            let head = gtk::Box::new(gtk::Orientation::Horizontal, 0);
            head.append(&gtk::Label::builder().label(title).css_classes(["look-name"]).xalign(0.0).hexpand(true).build());
            let v = look_value(&saved.look, k);
            let value = gtk::Label::builder().label(look_text(k, v)).css_classes(["look-value"]).build();
            head.append(&value);
            let scale = gtk::Scale::with_range(gtk::Orientation::Horizontal, lo, hi, step);
            scale.set_value(v);
            scale.set_focusable(false);
            scale.add_css_class("look");
            if k != "blur" && k != "amount" {
                scale.add_mark(if k == "speed" { 1.0 } else { 0.0 }, gtk::PositionType::Bottom, None);
            }
            let weak = Rc::downgrade(&a);
            scale.connect_value_changed(move |s| {
                if let Some(a) = weak.upgrade() {
                    a.set_look(look_with(a.look.get(), k, s.value()));
                }
            });
            if k == "amount" {
                let row = gtk::Box::new(gtk::Orientation::Horizontal, 4);
                row.add_css_class("swatches");
                for c in std::iter::once(None).chain(TINTS.iter().copied().map(Some)) {
                    let b = swatch(c, self.fg.clone());
                    b.set_tooltip_text(Some(if c.is_none() { "No tint" } else { "Tint" }));
                    let weak = Rc::downgrade(&a);
                    b.connect_clicked(move |_| {
                        let Some(a) = weak.upgrade() else { return };
                        let l = a.look.get();
                        let amount = if c.is_none() { 0 } else if l.amount == 0 { 25 } else { l.amount };
                        a.set_look(adjust::Look { tint: c, amount, ..l });
                    });
                    row.append(&b);
                }
                let name = gtk::Label::builder().label("Tint").css_classes(["look-name"]).xalign(0.0).build();
                side.append(&name);
                side.append(&row);
            }
            side.append(&head);
            side.append(&scale);
            a.controls.borrow_mut().push((k, scale, value));
        }
        let page_row = gtk::Box::new(gtk::Orientation::Horizontal, 18);
        page_row.append(&area);
        page_row.append(&side);
        let page = gtk::Box::new(gtk::Orientation::Vertical, 0);
        page.append(&page_row);
        page.append(&bar);

        a.set(a.framing.get());
        *self.adjuster.borrow_mut() = Some(a.clone());

        let (weak, fg) = (Rc::downgrade(&a), self.fg.clone());
        area.set_draw_func(move |_, cr, w, h| {
            if let Some(a) = weak.upgrade() {
                a.draw(cr, w as f64, h as f64, fg.get());
            }
        });
        let drag = gtk::GestureDrag::new();
        let weak = Rc::downgrade(&a);
        drag.connect_drag_begin(move |g, _, _| {
            if let Some(a) = weak.upgrade() {
                a.drag_from.set(a.framing.get());
                if let Some(w) = g.widget() {
                    w.set_cursor_from_name(Some("grabbing"));
                }
            }
        });
        let weak = Rc::downgrade(&a);
        drag.connect_drag_update(move |_, dx, dy| {
            let Some(a) = weak.upgrade() else { return };
            let (ux, uy) = a.per_unit.get();
            let f = a.drag_from.get();
            let mv = |d: f64, u: f64| if u.abs() > 0.5 { d / u } else { 0.0 };
            a.set(adjust::Framing { x: f.x + mv(dx, ux), y: f.y + mv(dy, uy), ..f });
        });
        drag.connect_drag_end(|g, _, _| {
            if let Some(w) = g.widget() {
                w.set_cursor_from_name(Some("grab"));
            }
        });
        area.add_controller(drag);
        let scroll = gtk::EventControllerScroll::new(gtk::EventControllerScrollFlags::VERTICAL);
        let weak = Rc::downgrade(&a);
        scroll.connect_scroll(move |_, _, dy| {
            if let Some(a) = weak.upgrade() {
                a.zoom(if dy < 0.0 { 1.08 } else { 1.0 / 1.08 });
            }
            glib::Propagation::Stop
        });
        area.add_controller(scroll);

        let weak = Rc::downgrade(&a);
        centre.connect_clicked(move |_| {
            if let Some(a) = weak.upgrade() {
                a.set(adjust::Framing::default());
            }
        });
        let weak = Rc::downgrade(&a);
        reset.connect_clicked(move |_| {
            if let Some(a) = weak.upgrade() {
                a.set(adjust::Framing::default());
                a.set_look(adjust::Look::default());
            }
        });
        let weak = Rc::downgrade(&a);
        mode.connect_clicked(move |_| {
            if let Some(a) = weak.upgrade() {
                a.toggle_mode();
            }
        });
        let me = Rc::downgrade(self);
        apply.connect_clicked(move |_| {
            if let Some(me) = me.upgrade() {
                me.apply_adjusted();
            }
        });

        // the picture, upright and at most 1400 px, decoded off the main loop
        let (tx, rx) = async_channel::bounded(1);
        let picture = w.picture.clone();
        std::thread::spawn(move || {
            let _ = tx.send_blocking(thumbs::preview(&picture, 1400));
        });
        let weak = Rc::downgrade(&a);
        glib::spawn_future_local(async move {
            let Ok(got) = rx.recv().await else { return };
            let Some(a) = weak.upgrade() else { return };
            match got {
                Some(src) => {
                    *a.source.borrow_mut() = Some(src);
                    a.rebuild();
                    a.set(a.framing.get());
                }
                None => a.info.set_text("This picture could not be read"),
            }
        });
        page.upcast()
    }

    /// Keys of the framing view; None for the ones it leaves to the rest
    /// (Esc goes back without keeping anything).
    fn adjust_key(self: &Rc<Self>, a: &Adjuster, key: gdk::Key, mods: gdk::ModifierType) -> Option<glib::Propagation> {
        if mods.intersects(gdk::ModifierType::CONTROL_MASK | gdk::ModifierType::ALT_MASK | gdk::ModifierType::SUPER_MASK) {
            return None;
        }
        let step = if mods.contains(gdk::ModifierType::SHIFT_MASK) { 0.1 } else { 0.02 };
        match key {
            gdk::Key::Left => a.step(-step, 0.0),
            gdk::Key::Right => a.step(step, 0.0),
            gdk::Key::Up => a.step(0.0, -step),
            gdk::Key::Down => a.step(0.0, step),
            gdk::Key::plus | gdk::Key::equal | gdk::Key::KP_Add => a.zoom(1.08),
            gdk::Key::minus | gdk::Key::underscore | gdk::Key::KP_Subtract => a.zoom(1.0 / 1.08),
            gdk::Key::f | gdk::Key::F => a.toggle_mode(),
            gdk::Key::r | gdk::Key::R | gdk::Key::c | gdk::Key::C => a.set(adjust::Framing::default()),
            gdk::Key::Return | gdk::Key::KP_Enter | gdk::Key::ISO_Enter => self.apply_adjusted(),
            _ => return None,
        }
        Some(glib::Propagation::Stop)
    }

    /// Keeps the framing and puts the wallpaper on screen, with the usual
    /// transition.
    fn apply_adjusted(&self) {
        let Some(a) = self.adjuster.borrow().clone() else { return };
        let adj = adjust::Adjust { framing: a.framing.get(), look: a.look.get() };
        if std::env::var_os("FORGE_WALLPICKER_DRY").is_some() {
            println!("adjust {:?} {}", adj, a.wallpaper.path.display());
        } else if let Err(e) = adjust::save(&a.wallpaper.path, adj) {
            eprintln!("forge-wallpicker: framing: {e}");
        }
        self.apply(&a.wallpaper);
    }

    // ---------------------------------------------------------- settings

    /// Measures the animated wallpaper (a second, off the main loop) and
    /// shows it on the hardware decoding row.
    fn measure_later(self: &Rc<Self>) {
        if self.measuring.replace(true) {
            return;
        }
        let (tx, rx) = async_channel::bounded(1);
        std::thread::spawn(move || {
            // a restarted video needs a moment to start
            std::thread::sleep(Duration::from_millis(1500));
            let _ = tx.send_blocking(data::measure_animated());
        });
        let me = Rc::downgrade(self);
        glib::spawn_future_local(async move {
            let Ok(m) = rx.recv().await else { return };
            let Some(me) = me.upgrade() else { return };
            me.measuring.set(false);
            *me.perf.borrow_mut() = Some(m);
            if matches!(me.current(), Screen::Settings) {
                let keep = me.list.borrow().as_ref().and_then(|l| l.selected_row()).map(|r| r.index()).unwrap_or(0);
                me.refresh_list(keep);
            }
        });
    }

    fn settings_rows(&self) -> Vec<(&'static str, String)> {
        let s = &self.settings;
        let onoff = |k: &str| if s.get(k) == "true" { "On" } else { "Off" }.to_string();
        let interval = match s.get("interval").as_str() {
            "1440" => "1 day".to_string(),
            "60" => "1 hour".to_string(),
            v => format!("{v} min"),
        };
        let source = match s.get("categories").as_str() {
            "all" => "All wallpapers".to_string(),
            "current" => "Current category".to_string(),
            v => v.split(',').map(data::pretty).collect::<Vec<_>>().join(", "),
        };
        let colours = match data::colour_mode() {
            0 => "Theme colours",
            2 => "From the wallpaper, dark",
            3 => "From the wallpaper, light",
            _ => "From the wallpaper",
        };
        vec![
            ("slideshow", onoff("slideshow")),
            ("interval", interval),
            ("categories", source),
            ("order", if s.get("order") == "random" { "On" } else { "Off" }.into()),
            ("animated", if s.get("animated") == "true" { "Yes" } else { "No" }.into()),
            ("pause_fullscreen", onoff("pause_fullscreen")),
            ("pause_games", onoff("pause_games")),
            ("pause_covered", onoff("pause_covered")),
            ("anim_fps", fps_text(&s.get("anim_fps"))),
            ("ascii_fps", format!("{} per second", s.get("ascii_fps"))),
            ("anim_hwdec", {
                let on = s.get("anim_hwdec") != "false";
                match self.perf.borrow().as_ref() {
                    Some(m) => format!("{}  \u{00B7}  now: {m}", if on { "On" } else { "Off" }),
                    None => if on { "On" } else { "Off" }.to_string(),
                }
            }),
            ("transition", data::pretty(&s.get("transition"))),
            ("ascii_transition", onoff("ascii_transition")),
            ("ascii_transition_style", choice_text("ascii_transition_style", &s.get("ascii_transition_style"))),
            ("duration", format!("{} s", s.get("duration"))),
            ("colours", colours.into()),
            ("open", String::new()),
            ("reset", String::new()),
        ]
    }

    fn new_list(self: &Rc<Self>, on_activate: impl Fn(&Rc<App>, i32) + 'static) -> gtk::ListBox {
        let list = gtk::ListBox::builder()
            .selection_mode(gtk::SelectionMode::Single)
            .activate_on_single_click(true)
            .css_classes(["settings"])
            .build();
        list.set_width_request(560);
        list.set_halign(gtk::Align::Center);
        let me = Rc::downgrade(self);
        list.connect_row_activated(move |_, row| {
            if let Some(me) = me.upgrade() {
                on_activate(&me, row.index());
            }
        });
        *self.list.borrow_mut() = Some(list.clone());
        list
    }

    fn row(name: &str, value: &str, check: bool, more: bool) -> gtk::ListBoxRow {
        let b = gtk::Box::new(gtk::Orientation::Horizontal, 12);
        let n = gtk::Label::builder().label(name).xalign(0.0).hexpand(true).css_classes(["setting"]).build();
        b.append(&n);
        if check {
            b.append(&gtk::Image::builder().icon_name("object-select-symbolic").css_classes(["check"]).build());
        } else if !value.is_empty() {
            b.append(&gtk::Label::builder().label(value).css_classes(["value"]).build());
            if more {
                b.append(&gtk::Image::builder().icon_name("go-next-symbolic").css_classes(["value"]).build());
            }
        }
        let r = gtk::ListBoxRow::builder().child(&b).build();
        r.set_cursor_from_name(Some("pointer"));
        r
    }

    fn settings_page(self: &Rc<Self>) -> gtk::Widget {
        if self.perf.borrow().is_none() {
            self.measure_later();
        }
        let rows = self.settings_rows();
        let list = self.new_list(|me, i| {
            let key = me.settings_rows()[i as usize].0;
            let s = &me.settings;
            let flip = |k: &str, a: &str, b: &str| s.put(k, if s.get(k) == a { b } else { a });
            match key {
                "slideshow" => {
                    flip("slideshow", "true", "false");
                    let _ = Command::new("systemctl").args(["--user", "start", "forge-slideshow.service"]).spawn();
                }
                "order" => flip("order", "random", "sequential"),
                "ascii_transition" => flip("ascii_transition", "true", "false"),
                "animated" => flip("animated", "true", "false"),
                "pause_fullscreen" => {
                    flip("pause_fullscreen", "true", "false");
                    restart_animated();
                }
                "pause_games" | "pause_covered" => {
                    flip(key, "true", "false");
                    let _ = Command::new("forge-wallpause").arg("check").spawn();
                }
                "anim_hwdec" => {
                    flip("anim_hwdec", "true", "false");
                    restart_animated();
                    me.measure_later();
                }
                "open" => {
                    let _ = Command::new("xdg-open").arg(data::root()).spawn();
                    me.window.close();
                    return;
                }
                "reset" => s.reset(),
                k => {
                    me.go(Screen::Choice(k));
                    return;
                }
            }
            me.refresh_list(i);
        });
        for (k, v) in rows {
            let name = setting_title(k);
            let more = !choices(k).is_empty();
            list.append(&Self::row(name, &v, false, more));
        }
        self.scrolled_list(&list)
    }

    fn refresh_list(self: &Rc<Self>, keep: i32) {
        self.show();
        if let Some(list) = self.list.borrow().as_ref() {
            if let Some(r) = list.row_at_index(keep) {
                list.select_row(Some(&r));
                r.grab_focus();
            }
        }
    }

    fn choice_page(self: &Rc<Self>, key: &'static str) -> gtk::Widget {
        let opts = choices(key);
        let current = if key == "colours" { data::colour_mode().to_string() } else { self.settings.get(key) };
        let o2 = opts.clone();
        let list = self.new_list(move |me, i| {
            let (v, _) = &o2[i as usize];
            if key == "colours" {
                data::set_colour_mode(v.parse().unwrap_or(1));
            } else {
                me.settings.put(key, v);
            }
            if key == "anim_fps" || key == "ascii_fps" {
                restart_animated();
                me.measure_later();
            }
            me.stack.borrow_mut().pop();
            let idx = me.settings_rows().iter().position(|(k, _)| *k == key).unwrap_or(0) as i32;
            me.refresh_list(idx);
        });
        for (v, label) in &opts {
            list.append(&Self::row(label, "", *v == current, false));
        }
        let w = self.scrolled_list(&list);
        if let Some(i) = opts.iter().position(|(v, _)| *v == current) {
            let l = list.clone();
            glib::idle_add_local_once(move || {
                if let Some(r) = l.row_at_index(i as i32) {
                    l.select_row(Some(&r));
                    r.grab_focus();
                }
            });
        }
        w
    }

    fn scrolled_list(&self, list: &gtk::ListBox) -> gtk::Widget {
        gtk::ScrolledWindow::builder()
            .hscrollbar_policy(gtk::PolicyType::Never)
            .vexpand(true)
            .child(list)
            .build()
            .upcast()
    }
}

/// The label of a choice's current value.
fn choice_text(key: &str, v: &str) -> String {
    choices(key).into_iter().find(|(k, _)| k == v).map(|(_, l)| l.split(" (").next().unwrap_or("").to_string()).unwrap_or_else(|| v.to_string())
}

fn fps_text(v: &str) -> String {
    match v {
        "15" | "24" | "30" | "60" => format!("{v} per second"),
        _ => "The video's own".into(),
    }
}

/// The animated wallpaper again with new settings (nothing if none plays).
fn restart_animated() {
    let _ = Command::new("forge-wallapply").arg("--restore").spawn();
}

fn setting_title(k: &str) -> &'static str {
    match k {
        "slideshow" => "Slideshow",
        "interval" => "Change every",
        "categories" => "Slideshow source",
        "order" => "Shuffle",
        "animated" => "Include animated in slideshow",
        "pause_fullscreen" => "Pause animated when fullscreen",
        "pause_games" => "Pause animated with games",
        "pause_covered" => "Pause animated when windows cover it",
        "anim_fps" => "Animated frame rate",
        "anim_hwdec" => "Hardware decoding",
        "ascii_fps" => "ASCII wallpaper frame rate",
        "ascii_transition" => "ASCII transition",
        "ascii_transition_style" => "ASCII transition style",
        "transition" => "Transition",
        "duration" => "Transition length",
        "colours" => "Colours",
        "open" => "Open wallpapers folder",
        "reset" => "Reset to defaults",
        _ => "",
    }
}

fn choice_title(k: &str) -> &'static str {
    setting_title(k)
}

fn choices(key: &str) -> Vec<(String, String)> {
    let v = |a: &[(&str, &str)]| a.iter().map(|(x, y)| (x.to_string(), y.to_string())).collect();
    match key {
        "interval" => v(&[("5", "5 min"), ("15", "15 min"), ("30", "30 min"), ("60", "1 hour"), ("1440", "1 day")]),
        "categories" => {
            let mut o: Vec<(String, String)> = v(&[
                ("all", "All wallpapers"),
                (data::FAVORITES, "Favorites"),
                ("current", "Current category"),
            ]);
            for c in data::categories().into_iter().skip(1) {
                if let Source::Folder(_) = c.source {
                    o.push((c.key.clone(), c.label.clone()));
                }
            }
            o
        }
        "transition" => v(&[
            ("auto", "Auto (fade, wipe for next and previous)"),
            ("fade", "Fade"),
            ("grow", "Grow"),
            ("wipe", "Wipe"),
            ("random", "Random"),
        ]),
        "anim_fps" => v(&[("native", "The video's own"), ("60", "60 per second"), ("30", "30 per second"), ("24", "24 per second"), ("15", "15 per second")]),
        "ascii_fps" => v(&[("10", "10 per second"), ("15", "15 per second"), ("20", "20 per second"), ("30", "30 per second")]),
        "ascii_transition_style" => v(&[
            ("grano", "Grain (a soft dissolve through fine dots)"),
            ("barrido", "Sweep (a soft line of fine characters)"),
        ]),
        "duration" => v(&[("0.5", "0.5 s"), ("0.7", "0.7 s"), ("0.9", "0.9 s"), ("1.2", "1.2 s")]),
        "colours" => v(&[
            ("1", "From the wallpaper"),
            ("2", "From the wallpaper, dark"),
            ("3", "From the wallpaper, light"),
            ("0", "Theme colours"),
        ]),
        _ => vec![],
    }
}

fn empty_state(heart: Option<Rgb>, title: &str, text: &str) -> gtk::Widget {
    let b = gtk::Box::new(gtk::Orientation::Vertical, 0);
    b.set_valign(gtk::Align::Center);
    b.set_halign(gtk::Align::Center);
    b.set_vexpand(true);
    if let Some(fg) = heart {
        b.append(&heart_art(120, fg));
    }
    b.append(&gtk::Label::builder().label(title).css_classes(["empty-title"]).build());
    b.append(&gtk::Label::builder().label(text).css_classes(["empty-text"]).build());
    b.upcast()
}

// --------------------------------------------------------------------- main

fn build(gapp: &gtk::Application, start: Screen, t0: Instant) {
    let timing = std::env::var_os("FORGE_WALLPICKER_TIMING").is_some();
    if timing {
        eprintln!("forge-wallpicker: activate after {} ms", t0.elapsed().as_millis());
    }
    let display = gdk::Display::default().expect("no display");
    let provider = gtk::CssProvider::new();
    load_css(&provider);
    gtk::style_context_add_provider_for_display(&display, &provider, gtk::STYLE_PROVIDER_PRIORITY_USER);

    let geo = display
        .monitors()
        .item(0)
        .and_downcast::<gdk::Monitor>()
        .map(|m| m.geometry())
        .map(|g| (g.width(), g.height()))
        .unwrap_or((1920, 1080));
    // only its shape matters to the framing view
    let screen = (geo.0.max(1) as f64, geo.1.max(1) as f64);
    // as many columns as fit in about 62% of the screen, at most 7
    let cols = ((geo.0 as f64 * 0.62 - 48.0) / (TILE + 16 + GAP) as f64).floor().clamp(3.0, 7.0) as i32;
    let width = cols * (TILE + 16) + (cols - 1) * GAP + 2 * (24 + 22) + 24;
    let height = ((geo.1 as f64) * 0.74) as i32;

    let window = gtk::ApplicationWindow::builder().application(gapp).default_width(width).default_height(height).build();
    window.add_css_class("wallpicker");
    window.init_layer_shell();
    window.set_namespace(Some("forge-wallpicker"));
    window.set_layer(Layer::Overlay);
    window.set_keyboard_mode(KeyboardMode::Exclusive);

    let panel = gtk::Box::new(gtk::Orientation::Vertical, 0);
    panel.add_css_class("panel");
    // one size for every screen, so the panel never jumps between them
    panel.set_size_request(width - 48, height - 48);
    window.set_resizable(false);
    let header = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    header.add_css_class("header");
    let back = gtk::Button::builder().icon_name("go-previous-symbolic").css_classes(["back"]).tooltip_text("Back (Esc)").build();
    back.set_valign(gtk::Align::Center);
    let crumb = gtk::Label::builder().css_classes(["crumb"]).xalign(0.0).hexpand(true).build();
    let search = gtk::SearchEntry::builder().placeholder_text("Search").css_classes(["search"]).build();
    search.set_valign(gtk::Align::Center);
    header.append(&back);
    header.append(&crumb);
    header.append(&search);
    let content = gtk::Stack::builder().vexpand(true).build();
    let hint = gtk::Label::builder().css_classes(["hint"]).xalign(0.5).build();
    panel.append(&header);
    panel.append(&content);
    panel.append(&hint);
    window.set_child(Some(&panel));

    let (tx, rx) = async_channel::unbounded::<thumbs::Done>();
    let app = Rc::new(App {
        window: window.clone(),
        back: back.clone(),
        crumb,
        search: search.clone(),
        content,
        hint,
        stack: RefCell::new(vec![Screen::Home]),
        tiles: RefCell::new(vec![]),
        flow: RefCell::new(None),
        list: RefCell::new(None),
        pictures: RefCell::new(HashMap::new()),
        next_id: Cell::new(0),
        pool: thumbs::Pool::new(tx),
        favourites: RefCell::new(data::favourite_set()),
        fg: Rc::new(Cell::new(read_fg())),
        settings: Settings::open(),
        cols,
        screen,
        adjuster: RefCell::new(None),
        perf: RefCell::new(None),
        measuring: Cell::new(false),
        t0,
    });

    // decoded thumbnails arrive here
    let weak = Rc::downgrade(&app);
    glib::spawn_future_local(async move {
        while let Ok(d) = rx.recv().await {
            let Some(app) = weak.upgrade() else { break };
            let pic = app.pictures.borrow().get(&d.id).and_then(|w| w.upgrade());
            if let Some(pic) = pic {
                let fmt = if d.alpha { gdk::MemoryFormat::R8g8b8a8 } else { gdk::MemoryFormat::R8g8b8 };
                let tex = gdk::MemoryTexture::new(d.width, d.height, fmt, &d.pixels, d.stride);
                pic.set_paintable(Some(&tex));
            }
        }
    });

    let me = Rc::downgrade(&app);
    back.connect_clicked(move |_| {
        if let Some(me) = me.upgrade() {
            me.back();
        }
    });
    let me = Rc::downgrade(&app);
    search.connect_search_changed(move |_| {
        let Some(me) = me.upgrade() else { return };
        let flow = me.flow.borrow().clone();
        if let Some(flow) = flow {
            flow.invalidate_filter();
            let q = me.search.text().to_lowercase();
            let any = q.is_empty() || me.tiles.borrow().iter().any(|t| t.text.to_lowercase().contains(&q));
            if let Some(stack) = flow.ancestor(gtk::Stack::static_type()).and_downcast::<gtk::Stack>() {
                if stack != me.content {
                    stack.set_visible_child_name(if any { "grid" } else { "empty" });
                }
            }
        }
    });
    let me = Rc::downgrade(&app);
    search.connect_activate(move |_| {
        let Some(me) = me.upgrade() else { return };
        let flow = me.flow.borrow().clone();
        if let Some(flow) = flow {
            let q = me.search.text().to_lowercase();
            // Enter with an empty filter (or one the selection matches)
            // opens the selection; otherwise the first match
            if let Some(sel) = flow.selected_children().first() {
                if sel.is_child_visible() && sel.get_visible() {
                    let keep = me.tiles.borrow().iter().any(|t| &t.child == sel && t.text.to_lowercase().contains(&q));
                    if keep {
                        sel.activate();
                        return;
                    }
                }
            }
            let first = me.tiles.borrow().iter().find(|t| t.text.to_lowercase().contains(&q)).map(|t| t.child.clone());
            if let Some(c) = first {
                flow.select_child(&c);
                c.activate();
            }
        }
    });

    let keys = gtk::EventControllerKey::new();
    keys.set_propagation_phase(gtk::PropagationPhase::Capture);
    let me = Rc::downgrade(&app);
    keys.connect_key_pressed(move |_, key, _, mods| {
        let Some(me) = me.upgrade() else { return glib::Propagation::Proceed };
        let alt = mods.contains(gdk::ModifierType::ALT_MASK);
        let adjuster = me.adjuster.borrow().clone();
        if let Some(a) = adjuster {
            if let Some(stop) = me.adjust_key(&a, key, mods) {
                return stop;
            }
        }
        match key {
            gdk::Key::Escape => {
                me.back();
                glib::Propagation::Stop
            }
            gdk::Key::Left if alt => {
                me.back();
                glib::Propagation::Stop
            }
            gdk::Key::f | gdk::Key::F if alt => {
                me.toggle_selected();
                glib::Propagation::Stop
            }
            gdk::Key::a | gdk::Key::A if alt => {
                me.adjust_selected();
                glib::Propagation::Stop
            }
            gdk::Key::Left | gdk::Key::Right | gdk::Key::Up | gdk::Key::Down | gdk::Key::Home | gdk::Key::End
                if me.flow.borrow().is_some() && me.search.focus_child().is_none() =>
            {
                me.step(key);
                glib::Propagation::Stop
            }
            gdk::Key::Down if me.search.focus_child().is_some() => {
                me.focus_first();
                glib::Propagation::Stop
            }
            // typing anywhere filters: the letters go to the search field
            _ if me.search.is_visible()
                && me.search.focus_child().is_none()
                && !mods.intersects(gdk::ModifierType::CONTROL_MASK | gdk::ModifierType::ALT_MASK | gdk::ModifierType::SUPER_MASK) =>
            {
                let typed = key.to_unicode().filter(|c| !c.is_control());
                if let Some(c) = typed {
                    let text = format!("{}{c}", me.search.text());
                    me.search.set_text(&text);
                    me.search.grab_focus();
                    me.search.set_position(-1);
                    glib::Propagation::Stop
                } else if key == gdk::Key::BackSpace && !me.search.text().is_empty() {
                    let mut text = me.search.text().to_string();
                    text.pop();
                    me.search.set_text(&text);
                    glib::Propagation::Stop
                } else {
                    glib::Propagation::Proceed
                }
            }
            _ => glib::Propagation::Proceed,
        }
    });
    window.add_controller(keys);

    // the palette changes with the wallpaper: follow it
    let file = gio::File::for_path(colours_file());
    if let Ok(mon) = file.monitor_file(gio::FileMonitorFlags::NONE, gio::Cancellable::NONE) {
        let me = Rc::downgrade(&app);
        let prov = provider.clone();
        mon.connect_changed(move |_, _, _, ev| {
            if matches!(ev, gio::FileMonitorEvent::ChangesDoneHint | gio::FileMonitorEvent::Created) {
                load_css(&prov);
                if let Some(me) = me.upgrade() {
                    me.fg.set(read_fg());
                    for t in me.tiles.borrow().iter() {
                        if let Some(h) = &t.heart {
                            h.area.queue_draw();
                        }
                    }
                }
            }
        });
        // keep the monitor alive as long as the window
        unsafe { window.set_data("forge-monitor", mon) };
    }

    if std::env::var_os("FORGE_WALLPICKER_TIMING").is_some() {
        let me = Rc::downgrade(&app);
        window.connect_map(move |w| {
            let Some(clock) = w.frame_clock() else { return };
            let me = me.clone();
            let id: Rc<RefCell<Option<glib::SignalHandlerId>>> = Rc::new(RefCell::new(None));
            let id2 = id.clone();
            let c2 = clock.clone();
            *id.borrow_mut() = Some(clock.connect_after_paint(move |_| {
                if let Some(me) = me.upgrade() {
                    eprintln!("forge-wallpicker: first frame after {} ms", me.t0.elapsed().as_millis());
                }
                if let Some(h) = id2.borrow_mut().take() {
                    c2.disconnect(h);
                }
            }));
        });
        window.connect_close_request(|_| {
            if let Ok(s) = std::fs::read_to_string("/proc/self/status") {
                for l in s.lines().filter(|l| l.starts_with("VmRSS") || l.starts_with("VmHWM")) {
                    eprintln!("forge-wallpicker: {l}");
                }
            }
            glib::Propagation::Proceed
        });
    }

    // the window owns the picker for as long as it is open
    APP.with(|a| *a.borrow_mut() = Some(app.clone()));
    window.connect_destroy(|_| {
        let _ = APP.try_with(|a| a.borrow_mut().take());
    });

    if let Screen::Settings = start {
        app.stack.borrow_mut().push(Screen::Settings);
    }
    app.show();
    if timing {
        eprintln!("forge-wallpicker: built after {} ms", t0.elapsed().as_millis());
    }
    window.present();
    let me = Rc::downgrade(&app);
    glib::idle_add_local_once(move || {
        if let Some(me) = me.upgrade() {
            me.focus_first();
        }
    });
    // GTK has read them by now; the programs started from here should not
    for (k, v) in SPEED_ENV {
        if std::env::var(k).as_deref() == Ok(v) {
            std::env::remove_var(k);
        }
    }
    if timing {
        eprintln!("forge-wallpicker: presented after {} ms", t0.elapsed().as_millis());
    }

    // render the thumbnails still missing, quietly, once the panel is up
    glib::timeout_add_local_once(Duration::from_millis(400), || {
        if let Ok(exe) = std::env::current_exe() {
            let _ = Command::new("nice").args(["-n", "15"]).arg(exe).arg("--warm").spawn();
        }
    });
}

/// The brightest, most readable of each category's first pictures becomes
/// its cover (favourites keep their first one).
fn pick_covers() {
    let mut cats: Vec<Category> = data::categories().into_iter().filter(|c| !matches!(c.source, Source::Favorites)).collect();
    cats.extend(data::animated_themes());
    let covers: Vec<(String, PathBuf)> = cats
        .iter()
        .filter_map(|c| {
            let best = c
                .items
                .iter()
                .take(16)
                .filter_map(|w| thumbs::cover_score(&w.picture).map(|s| (s, &w.picture)))
                .max_by(|a, b| a.0.total_cmp(&b.0))?;
            Some((cover_key(c), best.1.clone()))
        })
        .collect();
    data::write_covers(&covers);
}

/// Folder and animated themes can share a name (Dune), so keep them apart.
fn cover_key(c: &Category) -> String {
    match c.source {
        Source::Animated(_) => format!("animated/{}", c.key),
        _ => c.key.clone(),
    }
}

/// The picture shown on a category tile.
fn cover_of(c: &Category, covers: &HashMap<String, PathBuf>) -> Option<PathBuf> {
    if !matches!(c.source, Source::Favorites) {
        if let Some(p) = data::cover_file(c) {
            return Some(p);
        }
        if let Some(p) = covers.get(&cover_key(c)).filter(|p| c.items.iter().any(|w| &w.picture == *p)) {
            return Some(p.clone());
        }
    }
    c.items.first().map(|w| w.picture.clone())
}

fn main() -> glib::ExitCode {
    let t0 = Instant::now();
    // Startup speed: GTK asks the desktop portal for settings this picker
    // does not use (about 60 ms), and the cairo renderer starts far faster
    // than a GPU one for a grid of small pictures. Either can be overridden.
    for (k, v) in SPEED_ENV {
        if std::env::var_os(k).is_none() {
            std::env::set_var(k, v);
        }
    }
    let args: Vec<String> = std::env::args().collect();
    if args.iter().any(|a| a == "--warm") {
        let mut pics: Vec<PathBuf> = data::categories().iter().flat_map(|c| c.items.iter().map(|w| w.picture.clone())).collect();
        pics.extend(data::animated_themes().iter().flat_map(|c| c.items.iter().map(|w| w.picture.clone())));
        thumbs::warm(&pics);
        pick_covers();
        return glib::ExitCode::SUCCESS;
    }
    let start = if args.iter().any(|a| a == "--settings") { Screen::Settings } else { Screen::Home };
    let gapp = gtk::Application::builder()
        .application_id("org.forge.wallpicker")
        .flags(gio::ApplicationFlags::default())
        .build();
    let open = Rc::new(Cell::new(false));
    gapp.connect_activate(move |a| {
        // a second SUPER+SHIFT+W closes the picker
        if open.replace(true) {
            a.quit();
            return;
        }
        build(a, start.clone(), t0);
    });
    gapp.run_with_args(&args[..1])
}
