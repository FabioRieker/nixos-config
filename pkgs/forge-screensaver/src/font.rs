//! The lettering: a small stroke font (round, even strokes) drawn into the
//! cell grid in one of three styles.
//!
//!   bloque  solid letters in half blocks with a deep 3D extrusion
//!   sombra  full-block letters with a thin box-line shadow
//!   contorno  a bright rim round every stroke over a dim fill
//!
//! and four angular logos drawn as character art (art.rs), scaled up whole:
//!
//!   filo    wide heavy blocks, square counters, chamfered corners
//!   runa    thin carved strokes with barbs and diagonal cuts
//!   gotica  blackletter: heavy stems, pointed tops, diamond feet
//!   sello   the runa letters in an angular frame between two swords
//!
//! The clock keeps the stroke font (bloque for the angular logos).

use std::f32::consts::PI;

use crate::{art, picked};

/// A logo drawn beforehand: one or more sizes (widest first), which letter
/// each cell belongs to (or found from the gaps), whether it may grow
/// taller than the stroke lettering, and whether it may be scaled up.
struct Art {
    sizes: Vec<&'static [&'static str]>,
    slots: Option<&'static [&'static str]>,
    tall: bool,
    scale: bool,
}

/// The slot of the frame of "sello": it casts no shadow.
const FRAME: u16 = 99;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Role {
    None,
    Face,
    Shade,
}

#[derive(Clone, Copy, Debug)]
pub struct Glyph {
    pub x: i32,
    pub y: i32,
    pub ch: char,
    pub fg: Role,
    /// background role (half-block cells with a face above a shade)
    pub bg: Role,
    /// position inside the lettering, 0..1 left to right / top to bottom
    pub gx: f32,
    pub gy: f32,
    /// which character of the string this cell belongs to
    pub slot: u16,
    /// small print (the date under the clock)
    pub small: bool,
}

pub struct Text {
    pub glyphs: Vec<Glyph>,
    pub x0: i32,
    pub y0: i32,
    pub x1: i32,
    pub y1: i32,
    /// stroke centre lines in cell coordinates (for drawn-in effects)
    pub strokes: Vec<Vec<(f32, f32)>>,
    pub w: i32,
    pub h: i32,
    mask: Vec<bool>,
}

impl Text {
    /// No lettering at all (ambient wallpapers): an empty box where the
    /// logo would be, so a scene still knows where its centre is.
    pub fn empty(cols: i32, rows: i32, area: (f32, f32, f32, f32)) -> Text {
        let (cx, cy, w, h) = area;
        let (w, h) = (w * 0.5, h * 0.5);
        Text {
            glyphs: Vec::new(),
            x0: (cx - w / 2.0) as i32,
            y0: (cy - h / 2.0) as i32,
            x1: (cx + w / 2.0) as i32,
            y1: (cy + h / 2.0) as i32,
            strokes: Vec::new(),
            w: cols,
            h: rows,
            mask: vec![false; (cols.max(0) * rows.max(0)) as usize],
        }
    }
    pub fn is_glyph(&self, x: i32, y: i32) -> bool {
        x >= 0 && y >= 0 && x < self.w && y < self.h && self.mask[(y * self.w + x) as usize]
    }
    pub fn cx(&self) -> f32 {
        (self.x0 + self.x1) as f32 / 2.0
    }
    pub fn cy(&self) -> f32 {
        (self.y0 + self.y1) as f32 / 2.0
    }
    pub fn width(&self) -> i32 {
        self.x1 - self.x0 + 1
    }
    pub fn height(&self) -> i32 {
        self.y1 - self.y0 + 1
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Style {
    Bloque,
    Sombra,
    Contorno,
    Filo,
    Runa,
    Gotica,
    Sello,
    Delta,
    Rebel,
    Bloody,
    Maguntia,
    Pirata,
    Medieval,
    Uncial,
    Rocker,
    Eagle,
    Fell,
    Metal,
}

/// The logos in turn by default ("elegidos").
pub const PICKED: [Style; 11] = [
    Style::Delta,
    Style::Rebel,
    Style::Bloody,
    Style::Maguntia,
    Style::Pirata,
    Style::Medieval,
    Style::Uncial,
    Style::Rocker,
    Style::Eagle,
    Style::Fell,
    Style::Metal,
];

pub const STYLES: [(&str, Style, &str); 18] = [
    ("bloque", Style::Bloque, "letras gruesas con relieve 3D"),
    ("sombra", Style::Sombra, "bloques llenos con sombra de linea"),
    ("contorno", Style::Contorno, "borde brillante y relleno tenue"),
    ("filo", Style::Filo, "bloques anchos y afilados, esquinas cortadas"),
    ("runa", Style::Runa, "trazo fino tallado, como una inscripcion runica"),
    ("gotica", Style::Gotica, "letra gotica: astas gruesas, pies de diamante"),
    ("sello", Style::Sello, "runas dentro de un emblema entre dos espadas"),
    ("delta", Style::Delta, "FIGlet Delta Corps Priest 1: bloques afilados"),
    ("rebel", Style::Rebel, "FIGlet DOS Rebel: bloques con sombra tramada"),
    ("bloody", Style::Bloody, "FIGlet Bloody: letras que gotean"),
    ("maguntia", Style::Maguntia, "UnifrakturMaguntia: fraktur clasica"),
    ("pirata", Style::Pirata, "Pirata One: gotica condensada"),
    ("medieval", Style::Medieval, "MedievalSharp: medieval afilada"),
    ("uncial", Style::Uncial, "Uncial Antiqua: uncial celta"),
    ("rocker", Style::Rocker, "New Rocker: gotica con espinas"),
    ("eagle", Style::Eagle, "Eagle Lake: caligrafia de pluma"),
    ("fell", Style::Fell, "IM Fell English SC: versalitas de imprenta antigua"),
    ("metal", Style::Metal, "Metal Mania: metal, bordes rotos"),
];

impl Style {
    pub fn parse(s: &str) -> Option<Style> {
        STYLES.iter().find(|(n, _, _)| *n == s).map(|(_, st, _)| *st)
    }
    fn stroke(self) -> f32 {
        match self {
            Style::Sombra => 1.8,
            Style::Contorno => 2.0,
            _ => 1.75,
        }
    }
    /// The character art of a logo drawn beforehand.
    fn art(self) -> Option<Art> {
        let own = |a: (&'static [&'static str], &'static [&'static str])| Art { sizes: vec![a.0], slots: Some(a.1), tall: false, scale: true };
        let fig = |a: &'static [&'static [&'static str]]| Art { sizes: a.to_vec(), slots: None, tall: true, scale: true };
        let face = |a: &'static [&'static [&'static str]]| Art { sizes: a.to_vec(), slots: None, tall: true, scale: false };
        Some(match self {
            Style::Filo => own(art::FILO),
            Style::Runa => own(art::RUNA),
            Style::Gotica => own(art::GOTICA),
            Style::Sello => own(art::SELLO),
            Style::Delta => fig(picked::DELTA),
            Style::Rebel => fig(picked::REBEL),
            Style::Bloody => fig(picked::BLOODY),
            Style::Maguntia => face(picked::MAGUNTIA),
            Style::Pirata => face(picked::PIRATA),
            Style::Medieval => face(picked::MEDIEVAL),
            Style::Uncial => face(picked::UNCIAL),
            Style::Rocker => face(picked::ROCKER),
            Style::Eagle => face(picked::EAGLE),
            Style::Fell => face(picked::FELL),
            Style::Metal => face(picked::METAL),
            _ => return None,
        })
    }
}

#[derive(Clone, Debug)]
pub enum Content {
    Logo,
    Clock { hh: u32, mm: u32, date: String },
}

pub const LOGO: &str = "ElSeto";

// ---- the stroke font -----------------------------------------------------
// Centre lines; cap height from y=1 to the baseline at y=9, x-height at 4.
// A stroke of width 2 then fills 0..10.

enum P {
    L(f32, f32, f32, f32),
    A(f32, f32, f32, f32, f32, f32),
}
use P::{A, L};

fn def(c: char) -> Vec<P> {
    match c {
        'E' => vec![L(1., 1., 1., 9.), L(1., 1., 6., 1.), L(1., 5., 5.2, 5.), L(1., 9., 6., 9.)],
        'l' => vec![L(1., 1., 1., 7.2), A(2.8, 7.2, 1.8, 1.8, 90., 180.), L(2.8, 9., 3.4, 9.)],
        'S' => vec![A(3.6, 3., 2.6, 2., 90., 335.), A(3.6, 7., 2.6, 2., -90., 155.)],
        'e' => vec![L(1., 6.2, 6.2, 6.2), A(3.6, 6.4, 2.6, 2.6, 52., 355.)],
        't' => vec![L(2., 1.6, 2., 7.2), A(3.8, 7.2, 1.8, 1.8, 90., 180.), L(3.8, 9., 4.6, 9.), L(0.2, 3.8, 4.4, 3.8)],
        'o' => vec![A(3.6, 6.4, 2.6, 2.6, 0., 360.)],
        '0' => vec![A(3., 5., 2., 4., 0., 360.)],
        '1' => vec![L(3.2, 1., 3.2, 9.), L(1.4, 2.6, 3.2, 1.)],
        '2' => vec![A(3., 3.2, 2., 2.2, 180., 380.), L(4.88, 3.95, 1., 9.), L(1., 9., 5.2, 9.)],
        '3' => vec![A(3., 3., 2., 2., 200., 450.), A(3., 7., 2.2, 2., -90., 160.)],
        '4' => vec![L(4.2, 1., 4.2, 9.), L(4.2, 1., 0.8, 6.4), L(0.8, 6.4, 5.4, 6.4)],
        '5' => vec![L(5., 1., 1.5, 1.), L(1.5, 1., 1.1, 5.4), A(3., 6.6, 2.2, 2.4, -150., 150.)],
        '6' => vec![A(3., 6.6, 2., 2.4, 0., 360.), L(1., 4.6, 1., 6.6), A(3.3, 4.6, 2.3, 3.6, 180., 295.)],
        '7' => vec![L(1., 1., 5.2, 1.), L(5.2, 1., 2.2, 9.)],
        '8' => vec![A(3., 3., 1.8, 2., 0., 360.), A(3., 7., 2.2, 2., 0., 360.)],
        '9' => vec![A(3., 3.4, 2., 2.4, 0., 360.), L(5., 3.4, 5., 5.4), A(2.7, 5.4, 2.3, 3.6, 0., 115.)],
        ':' => vec![L(1., 4.3, 1., 4.3), L(1., 7.9, 1., 7.9)],
        _ => vec![],
    }
}

fn polylines(c: char) -> Vec<Vec<(f32, f32)>> {
    def(c)
        .into_iter()
        .map(|p| match p {
            L(a, b, c, d) => vec![(a, b), (c, d)],
            A(cx, cy, rx, ry, a0, a1) => {
                let n = (((a1 - a0).abs() / 9.0).ceil() as usize).max(2);
                (0..=n)
                    .map(|i| {
                        let a = (a0 + (a1 - a0) * i as f32 / n as f32) * PI / 180.0;
                        (cx + rx * a.cos(), cy + ry * a.sin())
                    })
                    .collect()
            }
        })
        .collect()
}

fn seg_dist(p: (f32, f32), a: (f32, f32), b: (f32, f32)) -> f32 {
    let (vx, vy) = (b.0 - a.0, b.1 - a.1);
    let (wx, wy) = (p.0 - a.0, p.1 - a.1);
    let l2 = vx * vx + vy * vy;
    let t = if l2 > 0.0 { ((wx * vx + wy * vy) / l2).clamp(0.0, 1.0) } else { 0.0 };
    let (dx, dy) = (wx - vx * t, wy - vy * t);
    (dx * dx + dy * dy).sqrt()
}

struct Shape {
    segs: Vec<((f32, f32), (f32, f32), u16)>,
    lines: Vec<Vec<(f32, f32)>>,
    width: f32,
    dot: Vec<bool>,
}

/// Lay the string out in font units.
fn shape(s: &str, w: f32, tabular: bool) -> Shape {
    let gap = 1.25;
    let mut pen = 0.0;
    let mut segs = Vec::new();
    let mut lines = Vec::new();
    let mut dot = Vec::new();
    for (slot, c) in s.chars().enumerate() {
        let pl = polylines(c);
        let (mut mn, mut mx) = (f32::MAX, f32::MIN);
        for l in &pl {
            for &(x, _) in l {
                mn = mn.min(x);
                mx = mx.max(x);
            }
        }
        if pl.is_empty() {
            pen += 4.0;
            continue;
        }
        let adv = if tabular && c.is_ascii_digit() { 4.6 } else { mx - mn };
        let off = pen + w / 2.0 - mn + if tabular && c.is_ascii_digit() { (adv - (mx - mn)) / 2.0 } else { 0.0 };
        for l in pl {
            let l: Vec<(f32, f32)> = l.into_iter().map(|(x, y)| (x + off, y)).collect();
            for p in l.windows(2) {
                segs.push((p[0], p[1], slot as u16));
            }
            lines.push(l);
        }
        dot.push(c == ':');
        pen += adv + w + gap;
    }
    Shape { segs, lines, width: pen - gap, dot }
}

impl Shape {
    /// Distance from a point to the nearest stroke, and that stroke's slot.
    fn dist(&self, p: (f32, f32), w: f32) -> (f32, u16) {
        let mut best = (f32::MAX, 0u16);
        for &(a, b, slot) in &self.segs {
            // quick reject by box
            let r = w + 0.5;
            if p.0 < a.0.min(b.0) - r || p.0 > a.0.max(b.0) + r || p.1 < a.1.min(b.1) - r || p.1 > a.1.max(b.1) + r {
                continue;
            }
            let mut d = seg_dist(p, a, b);
            if self.dot.get(slot as usize) == Some(&true) {
                d /= 1.25; // the colon's dots are a little fuller
            }
            if d < best.0 {
                best = (d, slot);
            }
        }
        best
    }
}

/// Spanish date for under the clock.
pub fn date_es(wday: u32, mday: u32, mon: u32) -> String {
    const D: [&str; 7] = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"];
    const M: [&str; 12] = [
        "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre",
        "diciembre",
    ];
    let s = format!("{} · {} de {}", D[wday as usize % 7], mday, M[mon as usize % 12]).to_uppercase();
    // letter-spaced small capitals
    s.chars().map(|c| c.to_string()).collect::<Vec<_>>().join(" ")
}

/// Build the lettering for a `cols` x `rows` screen, centred on (`cx`, `cy`)
/// and no larger than `maxw` x `maxh` cells.
pub fn build(content: &Content, style: Style, cols: i32, rows: i32, area: (f32, f32, f32, f32)) -> Text {
    let (cx, cy, maxw, maxh) = area;
    if let (Content::Logo, Some(a)) = (content, style.art()) {
        return build_art(a, cols, rows, area);
    }
    let style = if style.art().is_some() { Style::Bloque } else { style };
    let w = style.stroke();
    let (s, tabular, date) = match content {
        Content::Logo => (LOGO.to_string(), false, None),
        Content::Clock { hh, mm, date } => (format!("{hh:02}:{mm:02}"), true, Some(date.clone())),
    };
    let sh = shape(&s, w, tabular);
    let (uw, uh) = (sh.width + w, 10.0 + 0.0);
    // units per column; a row is two columns tall
    let ux = (uw / maxw.max(4.0)).max(uh / (2.0 * maxh.max(2.0))).max(0.05);
    let uy = 2.0 * ux;
    let tw = (uw / ux).ceil() as i32;
    let th = (uh / uy).ceil() as i32;
    let ox = (cx - tw as f32 / 2.0).round() as i32;
    let oy = (cy - th as f32 / 2.0).round() as i32;
    let mut glyphs = Vec::new();
    let half = w / 2.0;

    match style {
        Style::Bloque => {
            // half-block pixels: one column wide, half a row tall (square)
            let (pw, ph) = (tw + 4, th * 2 + 4);
            let mut face = vec![0u16; (pw * ph) as usize]; // slot+1
            for py in 0..ph {
                for px in 0..pw {
                    let mut hits = 0;
                    let mut slot = 0;
                    for sy in 0..3 {
                        for sx in 0..3 {
                            let p = ((px as f32 + (sx as f32 + 0.5) / 3.0) * ux, (py as f32 + (sy as f32 + 0.5) / 3.0) * ux);
                            let (d, sl) = sh.dist(p, w);
                            if d <= half {
                                hits += 1;
                                slot = sl;
                            }
                        }
                    }
                    if hits >= 5 {
                        face[(py * pw + px) as usize] = slot + 1;
                    }
                }
            }
            // extrusion down and to the right
            let depth = ((0.62 / ux).round() as i32).clamp(1, 6);
            let at = |m: &Vec<u16>, x: i32, y: i32| if x < 0 || y < 0 || x >= pw || y >= ph { 0 } else { m[(y * pw + x) as usize] };
            let role = |x: i32, y: i32| -> (Role, u16) {
                let f = at(&face, x, y);
                if f > 0 {
                    return (Role::Face, f - 1);
                }
                for k in 1..=depth {
                    let s = at(&face, x - k, y - k);
                    if s > 0 {
                        return (Role::Shade, s - 1);
                    }
                }
                (Role::None, 0)
            };
            for cy_ in 0..(ph / 2 + 1) {
                for cx_ in 0..pw {
                    let (t, ts) = role(cx_, cy_ * 2);
                    let (b, bs) = role(cx_, cy_ * 2 + 1);
                    let (ch, fg, bg) = match (t, b) {
                        (Role::None, Role::None) => continue,
                        (x, y) if x == y => ('█', x, Role::None),
                        (x, Role::None) => ('▀', x, Role::None),
                        (Role::None, y) => ('▄', y, Role::None),
                        (x, y) => ('▀', x, y),
                    };
                    let slot = if t != Role::None { ts } else { bs };
                    glyphs.push(Glyph {
                        x: ox + cx_,
                        y: oy + cy_,
                        ch,
                        fg,
                        bg,
                        gx: cx_ as f32 / tw.max(1) as f32,
                        gy: cy_ as f32 / th.max(1) as f32,
                        slot,
                        small: false,
                    });
                }
            }
        }
        Style::Sombra => {
            let (pw, ph) = (tw + 3, th + 3);
            let mut face = vec![0u16; (pw * ph) as usize];
            for py in 0..ph {
                for px in 0..pw {
                    let mut hits = 0;
                    let mut slot = 0;
                    for sy in 0..3 {
                        for sx in 0..2 {
                            let p = ((px as f32 + (sx as f32 + 0.5) / 2.0) * ux, (py as f32 + (sy as f32 + 0.5) / 3.0) * uy);
                            let (d, sl) = sh.dist(p, w);
                            if d <= half {
                                hits += 1;
                                slot = sl;
                            }
                        }
                    }
                    if hits >= 3 {
                        face[(py * pw + px) as usize] = slot + 1;
                    }
                }
            }
            let f = |x: i32, y: i32| if x < 0 || y < 0 || x >= pw || y >= ph { 0 } else { face[(y * pw + x) as usize] };
            let shadow = |x: i32, y: i32| f(x, y) == 0 && f(x - 1, y - 1) > 0;
            for py in 0..ph {
                for px in 0..pw {
                    let (ch, role, slot) = if f(px, py) > 0 {
                        ('█', Role::Face, f(px, py) - 1)
                    } else if shadow(px, py) {
                        let (u, d, l, r) = (shadow(px, py - 1) || f(px, py - 1) > 0, shadow(px, py + 1), shadow(px - 1, py) || f(px - 1, py) > 0, shadow(px + 1, py));
                        let ch = match (u, d, l, r) {
                            (true, true, _, _) => '║',
                            (false, true, true, false) => '╗',
                            (false, true, false, true) => '╔',
                            (true, false, true, false) => '╝',
                            (true, false, false, true) => '╚',
                            (false, true, _, _) => '║',
                            (true, false, false, false) => '║',
                            _ => '═',
                        };
                        (ch, Role::Shade, f(px - 1, py - 1) - 1)
                    } else {
                        continue;
                    };
                    glyphs.push(Glyph {
                        x: ox + px,
                        y: oy + py,
                        ch,
                        fg: role,
                        bg: Role::None,
                        gx: px as f32 / tw.max(1) as f32,
                        gy: py as f32 / th.max(1) as f32,
                        slot,
                        small: false,
                    });
                }
            }
        }
        Style::Contorno => {
            // half-block pixels: a bright rim two pixels wide round each
            // stroke, the inside left as a dim fill
            let (pw, ph) = (tw + 4, th * 2 + 4);
            let rim = (0.9 * ux).max(ux * 2.0).min(half * 0.7);
            let mut px_role = vec![(Role::None, 0u16); (pw * ph) as usize];
            for py in 0..ph {
                for px in 0..pw {
                    let p = ((px as f32 + 0.5) * ux, (py as f32 + 0.5) * ux);
                    let (d, sl) = sh.dist(p, w);
                    if d <= half {
                        px_role[(py * pw + px) as usize] = (if d > half - rim { Role::Face } else { Role::Shade }, sl);
                    }
                }
            }
            let at = |x: i32, y: i32| if x < 0 || y < 0 || x >= pw || y >= ph { (Role::None, 0) } else { px_role[(y * pw + x) as usize] };
            for cy_ in 0..(ph / 2 + 1) {
                for cx_ in 0..pw {
                    let (t, ts) = at(cx_, cy_ * 2);
                    let (b, bs) = at(cx_, cy_ * 2 + 1);
                    let (ch, fg, bg) = match (t, b) {
                        (Role::None, Role::None) => continue,
                        (x, y) if x == y => ('█', x, Role::None),
                        (x, Role::None) => ('▀', x, Role::None),
                        (Role::None, y) => ('▄', y, Role::None),
                        (x, y) => ('▀', x, y),
                    };
                    glyphs.push(Glyph {
                        x: ox + cx_,
                        y: oy + cy_,
                        ch,
                        fg,
                        bg,
                        gx: cx_ as f32 / tw.max(1) as f32,
                        gy: cy_ as f32 / th.max(1) as f32,
                        slot: if t != Role::None { ts } else { bs },
                        small: false,
                    });
                }
            }
        }
        // the drawn logos are lettered as bloque (see above)
        _ => {}
    }

    let strokes: Vec<Vec<(f32, f32)>> = sh
        .lines
        .iter()
        .map(|l| l.iter().map(|&(x, y)| (ox as f32 + x / ux, oy as f32 + y / uy)).collect())
        .collect();

    if let Some(d) = date {
        let n = d.chars().count() as i32;
        let (x1, y1) = glyphs.iter().fold((i32::MIN, i32::MIN), |a, g| (a.0.max(g.x), a.1.max(g.y)));
        let x0 = glyphs.iter().map(|g| g.x).min().unwrap_or(0);
        let dx = ((x0 + x1) as f32 / 2.0 - n as f32 / 2.0).round() as i32;
        let dy = y1 + 2 + (th / 6).min(2);
        let nslots = s.chars().count() as u16;
        for (i, c) in d.chars().enumerate() {
            if c == ' ' {
                continue;
            }
            glyphs.push(Glyph {
                x: dx + i as i32,
                y: dy,
                ch: c,
                fg: Role::Face,
                bg: Role::None,
                gx: i as f32 / n.max(1) as f32,
                gy: 1.0,
                slot: nslots,
                small: true,
            });
        }
    }
    finish(glyphs, strokes, cols, rows)
}

/// One design cell scaled to `k` x `k` cells: the character at (i, j).
fn scaled(c: char, k: i32, i: i32, j: i32) -> Option<char> {
    let h = k / 2;
    let odd = k % 2 == 1;
    let r = |full: bool, part: bool, ch: char| if full { Some('█') } else if part { Some(ch) } else { None };
    match c {
        '█' => Some('█'),
        '▀' => r(j < h, odd && j == h, '▀'),
        '▄' => r(j > h || (!odd && j == h), odd && j == h, '▄'),
        '▌' => r(i < h, odd && i == h, '▌'),
        '▐' => r(i > h || (!odd && i == h), odd && i == h, '▐'),
        '◢' => r(i + j > k - 1, i + j == k - 1, '◢'),
        '◤' => r(i + j < k - 1, i + j == k - 1, '◤'),
        '◣' => r(j > i, j == i, '◣'),
        '◥' => r(i > j, i == j, '◥'),
        ' ' => None,
        // shades, quadrants and anything else: repeated
        c => Some(c),
    }
}

/// An angular logo: the art scaled up by the largest whole factor that
/// fits, with a hard shadow one cell down and to the right.
fn build_art(a: Art, cols: i32, rows: i32, area: (f32, f32, f32, f32)) -> Text {
    let (cx, cy, maxw, maxh) = area;
    // the frame of "sello" and the drawn logos may be taller than the
    // stroke lettering
    let maxh = maxh * if a.tall { 1.75 } else { 1.25 };
    let dims = |g: &[&str]| (g.iter().map(|r| r.chars().count()).max().unwrap_or(1).max(1) as i32, g.len().max(1) as i32);
    // the widest size that fits, scaled up by a whole factor if allowed
    let mut pick = (*a.sizes.last().unwrap_or(&&[][..]), 1);
    for g in &a.sizes {
        let (aw, ah) = dims(g);
        let k = (maxw / aw as f32).min(maxh / ah as f32).floor() as i32;
        if k >= 1 {
            pick = (*g, if a.scale { k } else { 1 });
            break;
        }
    }
    let (g, k) = pick;
    let grid: Vec<Vec<char>> = g.iter().map(|r| r.chars().collect()).collect();
    let (aw, ah) = dims(g);
    // which letter a cell belongs to: given, or counted from the gaps
    let slot_of: Vec<Vec<u16>> = match a.slots {
        Some(sl) => sl.iter().map(|r| r.chars().map(|c| match c.to_digit(10) { Some(6) => FRAME, Some(d) => d as u16, None => 0 }).collect()).collect(),
        None => {
            let used = |x: usize| grid.iter().any(|r| r.get(x).is_some_and(|&c| c != ' '));
            let mut col = vec![0u16; aw as usize];
            let (mut n, mut prev) = (0u16, false);
            for (x, c) in col.iter_mut().enumerate() {
                let u = used(x);
                if u && !prev && x > 0 {
                    n = (n + 1).min(FRAME - 1);
                }
                prev = u;
                *c = n;
            }
            grid.iter().map(|r| (0..r.len()).map(|x| col[x]).collect()).collect()
        }
    };
    let (tw, th) = (aw * k, ah * k);
    let ox = (cx - tw as f32 / 2.0).round() as i32;
    let oy = (cy - th as f32 / 2.0).round() as i32;
    let mut face: Vec<Option<(char, u16)>> = vec![None; (tw * th) as usize];
    for (y, row) in grid.iter().enumerate() {
        for (x, &c) in row.iter().enumerate() {
            let slot = slot_of.get(y).and_then(|r| r.get(x)).copied().unwrap_or(0);
            for j in 0..k {
                for i in 0..k {
                    if let Some(ch) = scaled(c, k, i, j) {
                        face[((y as i32 * k + j) * tw + x as i32 * k + i) as usize] = Some((ch, slot));
                    }
                }
            }
        }
    }
    let at = |x: i32, y: i32| if x < 0 || y < 0 || x >= tw || y >= th { None } else { face[(y * tw + x) as usize] };
    let mut glyphs = Vec::new();
    for y in 0..=th {
        for x in 0..=tw {
            let (ch, role, slot) = match (at(x, y), at(x - 1, y - 1)) {
                // light shade is the art's own shadow
                (Some(('░', s)), _) => ('░', Role::Shade, s),
                (Some((c, s)), _) => (c, Role::Face, s),
                // the frame of "sello" casts no shadow: it would double
                // every line
                (None, Some((c, s))) if s != FRAME && c != '░' => (c, Role::Shade, s),
                _ => continue,
            };
            glyphs.push(Glyph {
                x: ox + x,
                y: oy + y,
                ch,
                fg: role,
                bg: Role::None,
                gx: x as f32 / tw.max(1) as f32,
                gy: y as f32 / th.max(1) as f32,
                slot,
                small: false,
            });
        }
    }
    // strokes for the drawn-in effects: the runs of the design grid
    let filled = |x: i32, y: i32| x >= 0 && y >= 0 && y < ah && grid[y as usize].get(x as usize).is_some_and(|&c| c != ' ');
    let p = |x: f32, y: f32| (ox as f32 + x * k as f32, oy as f32 + y * k as f32);
    let mut strokes = Vec::new();
    for y in 0..ah {
        let mut x = 0;
        while x < aw {
            if filled(x, y) && !filled(x, y - 1) || filled(x, y) && !filled(x, y + 1) {
                let s = x;
                while x < aw && filled(x, y) && (!filled(x, y - 1) || !filled(x, y + 1)) {
                    x += 1;
                }
                if x - s >= 3 {
                    strokes.push(vec![p(s as f32 + 0.5, y as f32 + 0.5), p(x as f32 - 0.5, y as f32 + 0.5)]);
                }
            }
            x += 1;
        }
    }
    for x in 0..aw {
        let mut y = 0;
        while y < ah {
            if filled(x, y) && !filled(x - 1, y) {
                let s = y;
                while y < ah && filled(x, y) && !filled(x - 1, y) {
                    y += 1;
                }
                if y - s >= 2 {
                    strokes.push(vec![p(x as f32 + 0.5, s as f32 + 0.5), p(x as f32 + 0.5, y as f32 - 0.5)]);
                }
            }
            y += 1;
        }
    }
    finish(glyphs, strokes, cols, rows)
}

fn finish(glyphs: Vec<Glyph>, strokes: Vec<Vec<(f32, f32)>>, cols: i32, rows: i32) -> Text {
    let mut mask = vec![false; (cols.max(0) * rows.max(0)) as usize];
    let (mut x0, mut y0, mut x1, mut y1) = (i32::MAX, i32::MAX, i32::MIN, i32::MIN);
    for g in &glyphs {
        if g.x >= 0 && g.y >= 0 && g.x < cols && g.y < rows {
            mask[(g.y * cols + g.x) as usize] = true;
        }
        if !g.small {
            x0 = x0.min(g.x);
            y0 = y0.min(g.y);
            x1 = x1.max(g.x);
            y1 = y1.max(g.y);
        }
    }
    if x0 > x1 {
        (x0, y0, x1, y1) = (cols / 2, rows / 2, cols / 2, rows / 2);
    }
    Text { glyphs, x0, y0, x1, y1, strokes, w: cols, h: rows, mask }
}
