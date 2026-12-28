//! The scenes. Each one is a short story: the lettering enters, holds,
//! then leaves, over 25-40 s.

use crate::canvas::Canvas;
use crate::font::{Glyph, Role, Style, Text};
use crate::palette::Palette;
use crate::util::Rgb;

mod agujero;
mod aurora;
mod bandada;
mod bonsai;
mod constelacion;
mod disolver;
pub use disolver::Burst;
mod dunas;
mod fragua;
mod katana;
mod marea;
mod mural;
mod neon;
mod sumi;

pub struct Scene {
    pub cols: i32,
    pub rows: i32,
    pub pal: Palette,
    pub text: Text,
    pub style: Style,
    pub clock: bool,
    pub seed: u64,
    /// per glyph: how much of it shows (the clock's minute change)
    pub alpha: Vec<f32>,
    /// bumped whenever `text` is replaced
    pub version: u32,
    /// the same lettering laid out elsewhere (bonsai puts it beside the tree)
    pub relayout: Box<dyn Fn((f32, f32, f32, f32)) -> Text>,
}

impl Scene {
    pub fn face(&self, g: &Glyph) -> Rgb {
        if g.small {
            return self.pal.dim.lerp(self.pal.text, 0.35);
        }
        let k = (g.gy * 0.9 + g.gx * 0.15).clamp(0.0, 1.0);
        self.pal.main.lerp(self.pal.second, k)
    }
    pub fn shade(&self, g: &Glyph) -> Rgb {
        if self.style == Style::Sombra {
            // the box-line shadow is thin: it needs a lighter colour to show
            return self.pal.second.lerp(self.pal.bg, 0.25 + g.gy * 0.25);
        }
        self.pal.shade.lerp(self.pal.second.lerp(self.pal.bg, 0.7), g.gy * 0.6)
    }
    pub fn role(&self, g: &Glyph, r: Role) -> Option<Rgb> {
        match r {
            Role::None => None,
            Role::Face => Some(self.face(g)),
            Role::Shade => Some(self.shade(g)),
        }
    }
    /// Natural colours of a glyph cell: foreground and optional background.
    pub fn colors(&self, g: &Glyph) -> (Rgb, Option<Rgb>) {
        (self.role(g, g.fg).unwrap_or(self.pal.main), self.role(g, g.bg))
    }
    pub fn a(&self, i: usize) -> f32 {
        *self.alpha.get(i).unwrap_or(&1.0)
    }
    /// Draw glyph `g` at (x, y) with its own character.
    pub fn put(&self, cv: &mut Canvas, g: &Glyph, x: i32, y: i32, fg: Rgb, bg: Option<Rgb>, a: f32) {
        if a <= 0.02 {
            return;
        }
        if let Some(b) = bg {
            cv.tint(x, y, b, a);
        }
        cv.puta(x, y, g.ch, fg, a);
    }
    /// Draw the whole lettering in place with a colour function.
    pub fn draw_text(&self, cv: &mut Canvas, a: f32, col: &dyn Fn(usize, &Glyph, Rgb) -> Rgb) {
        for (i, g) in self.text.glyphs.iter().enumerate() {
            let (f, b) = self.colors(g);
            self.put(cv, g, g.x, g.y, col(i, g, f), b.map(|b| col(i, g, b)), a * self.a(i));
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Tm {
    /// end of the entrance
    pub enter: f32,
    /// end of the hold
    pub hold: f32,
    /// end of the scene
    pub len: f32,
}

impl Tm {
    pub fn p_in(&self, t: f32) -> f32 {
        (t / self.enter).clamp(0.0, 1.0)
    }
    pub fn p_out(&self, t: f32) -> f32 {
        ((t - self.hold) / (self.len - self.hold)).clamp(0.0, 1.0)
    }
}

pub trait Effect {
    fn draw(&mut self, sc: &Scene, t: f32, dt: f32, cv: &mut Canvas);
}

pub const LIST: &[(&str, &str)] = &[
    ("katana", "hojas al viento; un tajo parte las letras, se separan y vuelven a unirse"),
    ("fragua", "el metal se calienta del rojo al blanco, cada martillazo suelta chispas y se enfría"),
    ("sumi", "gotas de tinta caen y se extienden; las letras florecen como pinceladas"),
    ("dunas", "el viento trae la arena que forma las letras y luego se las lleva"),
    ("agujero", "estrellas curvadas alrededor de un disco de acreción; las letras orbitan y se posan"),
    ("bandada", "cientos de pájaros vuelan juntos y se posan formando las letras"),
    ("neon", "lluvia de noche, un rótulo de neón que parpadea y se refleja en los charcos"),
    ("constelacion", "aparecen estrellas y se unen con líneas finas que dibujan las letras"),
    ("marea", "las olas se retiran y dejan las letras escritas en espuma"),
    ("bonsai", "un árbol crece rama a rama, florece y suelta pétalos junto a las letras"),
    ("aurora", "cortinas de luz sobre montañas en silueta; las letras brillan"),
    ("mural", "el fondo de pantalla en caracteres, descubierto por un foco que se mueve"),
    ("disolver", "las letras se forman de partículas; con cada minuto los dígitos se rehacen"),
];

pub fn make(name: &str, sc: &Scene, tm: Tm) -> Option<Box<dyn Effect>> {
    Some(match name {
        "katana" => katana::new(sc, tm),
        "fragua" => fragua::new(sc, tm),
        "sumi" => sumi::new(sc, tm),
        "dunas" => dunas::new(sc, tm),
        "agujero" => agujero::new(sc, tm),
        "bandada" => bandada::new(sc, tm),
        "neon" => neon::new(sc, tm),
        "constelacion" => constelacion::new(sc, tm),
        "marea" => marea::new(sc, tm),
        "bonsai" => bonsai::new(sc, tm),
        "aurora" => aurora::new(sc, tm),
        "mural" => mural::new(sc, tm),
        "disolver" => disolver::new(sc, tm),
        _ => return None,
    })
}

/// A free particle (sparks, grains, leaves...).
#[derive(Clone, Copy, Debug)]
pub struct Part {
    pub x: f32,
    pub y: f32,
    pub vx: f32,
    pub vy: f32,
    pub life: f32,
    pub age: f32,
    pub ch: char,
    pub col: Rgb,
}

impl Part {
    pub fn step(&mut self, dt: f32, gravity: f32, drag: f32) {
        self.vy += gravity * dt;
        let k = (1.0 - drag * dt).max(0.0);
        self.vx *= k;
        self.vy *= k;
        self.x += self.vx * dt;
        self.y += self.vy * dt;
        self.age += dt;
    }
    pub fn alive(&self) -> bool {
        self.age < self.life
    }
    pub fn fade(&self) -> f32 {
        (1.0 - self.age / self.life).clamp(0.0, 1.0)
    }
}

/// Glow map: how close each cell is to the lettering (1 on it, falling off
/// over `r` cells, with rows counted double so the glow is round).
pub fn glow_map(text: &Text, cols: i32, rows: i32, r: i32) -> Vec<f32> {
    let mut m = vec![0f32; (cols * rows).max(0) as usize];
    for g in &text.glyphs {
        if g.small {
            continue;
        }
        for dy in -r / 2 - 1..=r / 2 + 1 {
            for dx in -r..=r {
                let (x, y) = (g.x + dx, g.y + dy);
                if x < 0 || y < 0 || x >= cols || y >= rows {
                    continue;
                }
                let d = ((dx * dx) as f32 + (dy * dy * 4) as f32).sqrt() / r as f32;
                let v = (1.0 - d).max(0.0).powi(2);
                let c = &mut m[(y * cols + x) as usize];
                if v > *c {
                    *c = v;
                }
            }
        }
    }
    m
}
