//! forge-powermenu-run: the session menu in text mode. One of the ElSeto
//! logos on top, five cards (Apagar, Reiniciar, Bloquear, Suspender, Cerrar
//! sesión) over the blurred wallpaper. ← → / Tab / the mouse choose, Intro
//! or a click accepts, Esc closes. Apagar and Reiniciar ask for a second
//! press. The chosen icon breaks into dust before the action runs.
//!
//!   forge-powermenu-run [--dry-run] [--logo NAME] [--fps N]
//!       in this terminal (the launcher opens it full screen in kitty)
//!   forge-powermenu-run simulate --keys "right enter" [--cols C --rows R]
//!       run a scripted session without a terminal; prints what it would do
//!   forge-powermenu-run record OUT.mp4|OUT.png --keys "..." [--screen WxH]
//!       [--font-px PX] [--fps F] [--size WxH] [--seconds S] [--at T]
//!       a headless preview (nothing is ever executed)
//!
//! The icons are pictures sent with kitty's graphics protocol (sharp at any
//! size); --no-pictures draws them in half blocks instead.
//!
//! --dry-run (or FORGE_POWERMENU_DRY_RUN=1) prints the command instead of
//! running it; FORGE_POWERMENU_LOG=FILE also appends it there.

#![allow(dead_code)]

include!("shared.rs");
mod icons;
mod ui;

use canvas::Canvas;
use font::{Content, Role, Style, Text};
use icons::Icon;
use palette::Palette;
use std::time::Instant;
use ui::{Ev, Frame};
use util::*;

struct Action {
    label: &'static str,
    /// "Pulsa otra vez para ..." when it needs a second press
    confirm: Option<&'static str>,
    key: char,
    icon: Icon,
    cmd: &'static str,
}

const ACTIONS: [Action; 5] = [
    Action { label: "Apagar", confirm: Some("apagar"), key: 'a', icon: Icon::Power, cmd: "systemctl poweroff" },
    Action { label: "Reiniciar", confirm: Some("reiniciar"), key: 'r', icon: Icon::Restart, cmd: "systemctl reboot" },
    // the same lock the system uses (hypridle, SUPER+L): logind's lock signal
    Action { label: "Bloquear", confirm: None, key: 'b', icon: Icon::Lock, cmd: "loginctl lock-session" },
    Action { label: "Suspender", confirm: None, key: 's', icon: Icon::Moon, cmd: "systemctl suspend" },
    Action { label: "Cerrar sesión", confirm: None, key: 'c', icon: Icon::Logout, cmd: "hyde-shell logout" },
];

const DUST: &[char] = &['·', '.', ':', '*', '+', '\'', '•'];
const CONFIRM_SECS: f32 = 5.0;
/// how long the chosen icon takes to dissolve before the action runs
const ACT_SECS: f32 = 0.95;

#[derive(Clone, Copy)]
struct Card {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    /// icon size in pixels (n x n; n/2 rows)
    n: i32,
}

impl Card {
    fn contains(&self, x: i32, y: i32) -> bool {
        x >= self.x && x < self.x + self.w && y >= self.y && y < self.y + self.h
    }
    fn icon_origin(&self) -> (i32, i32) {
        (self.x + (self.w - self.n) / 2, (self.y + 2) * 2)
    }
}

struct Particle {
    x: f32,
    y: f32,
    vx: f32,
    vy: f32,
    born: f32,
    col: Rgb,
    ch: char,
}

enum Out {
    Quit,
    Act(usize),
}

struct Menu {
    cols: i32,
    rows: i32,
    pal: Palette,
    logo: Text,
    cards: Vec<Card>,
    sel: usize,
    confirm: Option<(usize, f32)>,
    acting: Option<(usize, f32)>,
    parts: Vec<Particle>,
    closing: Option<f32>,
    backdrop: Option<Vec<Rgb>>,
    backdrop_t: f32,
    seed: u64,
    /// cell size in pixels when the icons are real pictures (kitty)
    cell: Option<(usize, usize)>,
    /// per card: the picture to show now (id, cell x, cell y), if any
    want: Vec<Option<(u32, i32, i32)>>,
    pics: std::collections::HashMap<u32, Vec<u8>>,
}

fn layout(cols: i32, rows: i32) -> Vec<Card> {
    let mut w = (cols / 9).clamp(18, 44);
    let mut gap = (w / 5).max(2);
    while 5 * w + 4 * gap > cols - 4 && w > 12 {
        w -= 1;
        gap = (w / 5).max(1);
    }
    let mut n = ((w as f32 * 0.52) as i32) & !1;
    // the icon must leave room for the label rows
    while n / 2 + 7 > rows / 2 && n > 6 {
        n -= 2;
    }
    let h = n / 2 + 7;
    let x0 = (cols - (5 * w + 4 * gap)) / 2;
    let y0 = ((rows as f32 * 0.6) as i32 - h / 2).min(rows - h - 4).max(0);
    (0..5).map(|i| Card { x: x0 + i * (w + gap), y: y0, w, h, n }).collect()
}

impl Menu {
    fn new(cols: i32, rows: i32, pal: Palette, style: Style, seed: u64) -> Menu {
        let cards = layout(cols, rows);
        let top = cards[0].y as f32;
        let area = (cols as f32 / 2.0, top * 0.48, (cols as f32 * 0.55).min(160.0), (top * 0.42).max(3.0));
        let logo = font::build(&Content::Logo, style, cols, rows, area);
        Menu {
            cols,
            rows,
            pal,
            logo,
            cards,
            sel: 2,
            confirm: None,
            acting: None,
            parts: Vec::new(),
            closing: None,
            backdrop: None,
            backdrop_t: 0.0,
            seed,
            cell: None,
            want: vec![None; 5],
            pics: Default::default(),
        }
    }

    fn card_at(&self, x: i32, y: i32) -> Option<usize> {
        self.cards.iter().position(|c| c.contains(x, y))
    }

    fn busy(&self) -> bool {
        self.acting.is_some() || self.closing.is_some()
    }

    fn press(&mut self, i: usize, t: f32) {
        self.sel = i;
        if ACTIONS[i].confirm.is_some() {
            match self.confirm {
                Some((c, t0)) if c == i && t - t0 < CONFIRM_SECS => {}
                _ => {
                    self.confirm = Some((i, t));
                    return;
                }
            }
        }
        self.confirm = None;
        self.act(i, t);
    }

    fn act(&mut self, i: usize, t: f32) {
        self.acting = Some((i, t));
        // the icon's pixels become dust, flying out from its centre
        let c = self.cards[i];
        let (ox, oy) = c.icon_origin();
        let mut rng = Rng::new(self.seed ^ 0x706d);
        let (cx, cy) = (ox as f32 + c.n as f32 / 2.0, (oy as f32 + c.n as f32 / 2.0) / 2.0);
        for k in 0..(c.n * c.n * 2) {
            let (px, py) = ((k / 2) % c.n, (k / 2) / c.n);
            {
                if ACTIONS[i].icon.cover(px, py, c.n) < 0.5 {
                    continue;
                }
                let (x, y) = ((ox + px) as f32 + rng.range(-0.4, 0.4), (oy + py) as f32 / 2.0 + rng.range(-0.25, 0.25));
                let (dx, dy) = (x - cx, (y - cy) * 2.0);
                let d = (dx * dx + dy * dy).sqrt().max(0.5);
                let sp = rng.range(6.0, 30.0);
                self.parts.push(Particle {
                    x,
                    y,
                    vx: dx / d * sp + rng.range(-5.0, 5.0),
                    vy: dy / d * sp * 0.5 + rng.range(-4.0, 1.0),
                    born: t + rng.range(0.0, 0.3) + (1.0 - (d / (c.n as f32 * 0.7)).min(1.0)) * 0.08,
                    col: self.icon_color(i, px, py, true),
                    ch: DUST[rng.below(DUST.len())],
                });
            }
        }
    }

    fn handle(&mut self, ev: Ev, t: f32) {
        if self.busy() {
            return;
        }
        let n = ACTIONS.len();
        let mv = |m: &mut Menu, s: usize| {
            if m.sel != s {
                m.sel = s;
                m.confirm = None;
            }
        };
        match ev {
            Ev::Left | Ev::BackTab | Ev::Char('h') => mv(self, (self.sel + n - 1) % n),
            Ev::Right | Ev::Tab | Ev::Char('l') => mv(self, (self.sel + 1) % n),
            Ev::Enter => self.press(self.sel, t),
            Ev::Esc | Ev::Char('q') => {
                if self.confirm.is_some() {
                    self.confirm = None;
                } else {
                    self.closing = Some(t);
                }
            }
            Ev::Hover(x, y) => {
                if let Some(i) = self.card_at(x, y) {
                    mv(self, i);
                }
            }
            Ev::Click(x, y) => {
                if let Some(i) = self.card_at(x, y) {
                    self.press(i, t);
                }
            }
            Ev::Char(c) => {
                if let Some(i) = ACTIONS.iter().position(|a| a.key == c.to_ascii_lowercase()) {
                    self.press(i, t);
                }
            }
            _ => {}
        }
    }

    /// Done? Returns what to do then.
    fn finished(&self, t: f32) -> Option<Out> {
        if let Some((i, t0)) = self.acting {
            if t - t0 >= ACT_SECS {
                return Some(Out::Act(i));
            }
        }
        if let Some(t0) = self.closing {
            if t - t0 >= 0.14 {
                return Some(Out::Quit);
            }
        }
        None
    }

    /// The picture's size in pixels for card `i`.
    fn pic_size(&self, i: usize) -> (usize, usize) {
        let (cw, chh) = self.cell.unwrap_or((8, 16));
        let n = self.cards[i].n as usize;
        (n * cw, n / 2 * chh)
    }

    /// Picture id for card `i` in a look: 0 dim, 1 chosen, 2 asking again, 3 lit up.
    fn pic_id(i: usize, look: u32) -> u32 {
        10 + i as u32 * 4 + look
    }

    /// The RGBA of a picture, drawn the first time it is needed.
    fn pic(&mut self, id: u32) -> &Vec<u8> {
        if !self.pics.contains_key(&id) {
            let i = ((id - 10) / 4) as usize;
            let look = (id - 10) % 4;
            let (w, h) = self.pic_size(i);
            let pal = self.pal.clone();
            let red = pal.red.readable(pal.bg, 5.0);
            let col = move |v: f32| -> [u8; 3] {
                let base = pal.main.lerp(pal.second, v * 0.9);
                let c = match look {
                    0 => base.lerp(pal.bg, 0.5).saturate(0.7),
                    2 => base.lerp(red, 0.8),
                    3 => base.lerp(Rgb(255, 255, 255), 0.45),
                    _ => base,
                };
                [c.0, c.1, c.2]
            };
            let px = icons::rgba(ACTIONS[i].icon, w, h, &col);
            self.pics.insert(id, px);
        }
        &self.pics[&id]
    }

    fn icon_color(&self, i: usize, px: i32, py: i32, lit: bool) -> Rgb {
        let n = self.cards[i].n.max(1) as f32;
        let k = (py as f32 / n * 0.85 + px as f32 / n * 0.15).clamp(0.0, 1.0);
        let base = self.pal.main.lerp(self.pal.second, k);
        let warn = self.confirm.map(|c| c.0 == i).unwrap_or(false);
        let base = if warn { base.lerp(self.pal.red.readable(self.pal.bg, 5.0), 0.75) } else { base };
        if lit {
            base
        } else {
            base.lerp(self.pal.bg, 0.55).saturate(0.7)
        }
    }

    fn draw(&mut self, t: f32, f: &mut Frame) {
        let pal = self.pal.clone();
        let open = ease_out(t / 0.26);
        // the wallpaper, blurred and darkened, fading in from the palette's dark
        let bk = match &self.backdrop {
            Some(_) => smooth(self.backdrop_t, self.backdrop_t + 0.3, t),
            None => 0.0,
        };
        let empty = Vec::new();
        f.backdrop(self.backdrop.as_ref().unwrap_or(&empty), pal.bg, 1.0 - 0.42 * bk * open, pal.bg);
        // vignette: darker toward the edges
        let (w, h) = (f.w as f32, f.h as f32);
        for y in 0..f.h {
            for x in 0..f.w {
                let (dx, dy) = ((x as f32 / w - 0.5) * 1.6, (y as f32 / h - 0.5) * 1.8);
                let v = (dx * dx + dy * dy).min(1.0);
                f.tint(x, y, pal.bg.scale(0.6), v * 0.55);
            }
        }

        // the logo, with a slow light sweeping across it
        let sweep = (t * 0.16).fract() * 2.2 - 0.6;
        let la = smooth(0.02, 0.3, t);
        for g in &self.logo.glyphs {
            let face = pal.main.lerp(pal.second, (g.gy * 0.9 + g.gx * 0.15).clamp(0.0, 1.0));
            let shade = pal.shade.lerp(pal.second.lerp(pal.bg, 0.7), g.gy * 0.6);
            let col = |r: Role| match r {
                Role::Face => Some(face),
                Role::Shade => Some(shade),
                Role::None => None,
            };
            let glow = (1.0 - ((g.gx - sweep) * 6.0).abs()).max(0.0) * 0.35;
            if let Some(b) = col(g.bg) {
                f.tint(g.x, g.y, b, la);
            }
            if let Some(c) = col(g.fg) {
                f.put(g.x, g.y, g.ch, c.lerp(Rgb(255, 255, 255), glow), la);
            }
        }

        let acting = self.acting;
        for (i, a) in ACTIONS.iter().enumerate() {
            let c = self.cards[i];
            let e = ease_out((t - 0.04 * i as f32) / 0.3);
            let dy = ((1.0 - e) * 2.0).round() as i32;
            let card = Card { y: c.y + dy, ..c };
            let sel = i == self.sel;
            let warn = self.confirm.map(|c| c.0 == i).unwrap_or(false);
            let gone = acting.map(|(j, _)| j != i).unwrap_or(false);
            let a_card = e * if gone { 0.45 } else { 1.0 };
            // glass
            for y in card.y..card.y + card.h {
                for x in card.x..card.x + card.w {
                    f.tint(x, y, pal.bg, 0.55 * a_card);
                    if sel {
                        f.tint(x, y, pal.main, 0.07 * a_card);
                    }
                }
            }
            let pulse = 0.85 + 0.15 * (t * 3.2).sin();
            let border = if warn {
                pal.red.readable(pal.bg, 5.0).scale(pulse.max(0.8))
            } else if sel {
                pal.main.lerp(pal.second, 0.2).scale(pulse)
            } else {
                pal.dim.lerp(pal.bg, 0.25)
            };
            f.boxed(card.x, card.y, card.w, card.h, border, a_card, sel);
            // the icon: a real picture in kitty, half-block pixels otherwise;
            // when chosen it lights up and breaks into dust
            let (ox, oy) = card.icon_origin();
            let act_t = acting.and_then(|(j, t0)| (j == i).then_some(t0));
            if self.cell.is_some() {
                let look = if act_t.is_some() {
                    3
                } else if warn {
                    2
                } else if sel {
                    1
                } else {
                    0
                };
                let shown = t > 0.12
                    && self.closing.is_none()
                    && match acting {
                        None => true,
                        Some((j, t0)) if j == i => t - t0 < 0.14,
                        Some((_, t0)) => t - t0 < 0.5,
                    };
                self.want[i] = shown.then_some((Self::pic_id(i, look), ox, oy / 2));
                // the other cards fade back while one is acting: their pictures go
            }
            for py in 0..card.n {
                if self.cell.is_some() {
                    break;
                }
                for px in 0..card.n {
                    let cov = a.icon.cover(px, py, card.n);
                    if cov <= 0.0 {
                        continue;
                    }
                    if let Some(t0) = act_t {
                        // this pixel has already turned to dust?
                        let k = hf(px, py, 7) * 0.3;
                        if t - t0 > k {
                            continue;
                        }
                    }
                    let col = self.icon_color(i, px, py, sel);
                    let col = if act_t.is_some() { col.lerp(Rgb(255, 255, 255), 0.35) } else { col };
                    f.px(ox + px, oy + py, col, cov.min(1.0) * a_card);
                }
            }
            // label and its key
            let ly = card.y + card.h - 4;
            let lc = if sel { pal.text } else { pal.dim.lerp(pal.text, 0.35) };
            f.text_center(card.x + card.w / 2, ly, a.label, lc, a_card);
            let key = format!("[{}]", a.key.to_ascii_uppercase());
            f.text_center(card.x + card.w / 2, ly + 2, &key, pal.dim.lerp(pal.bg, 0.2), a_card * 0.9);
        }

        // the second press, and the keys
        let cy = self.cards[0].y + self.cards[0].h + 2;
        if let Some((i, t0)) = self.confirm {
            let left = (CONFIRM_SECS - (t - t0)).max(0.0);
            if left <= 0.0 {
                self.confirm = None;
            } else if let Some(v) = ACTIONS[i].confirm {
                let k = 0.75 + 0.25 * (t * 5.0).sin();
                let red = pal.red.readable(pal.bg, 5.0);
                f.text_center(self.cols / 2, cy, &format!("Pulsa otra vez para {v}"), red, k);
                // the time left, as a shrinking bar
                let bw = 26;
                let n = (bw as f32 * left / CONFIRM_SECS).ceil() as i32;
                let x0 = self.cols / 2 - bw / 2;
                for k in 0..bw {
                    f.put(x0 + k, cy + 1, if k < n { '━' } else { '─' }, if k < n { red } else { pal.dim.lerp(pal.bg, 0.4) }, 0.9);
                }
            }
        }
        let hint = "←  →  elegir      Intro  aceptar      Esc  cerrar";
        f.text_center(self.cols / 2, self.rows - 3, hint, pal.dim, smooth(0.15, 0.45, t) * 0.9);

        // dust from the chosen icon
        for p in &self.parts {
            let age = t - p.born;
            if age < 0.0 {
                continue;
            }
            let drag = (1.0 - (-age * 2.2).exp()) / 2.2;
            let (x, y) = (p.x + p.vx * drag, p.y + p.vy * drag + age * age * 1.2);
            let k = 1.0 - smooth(0.25, 0.7, age);
            f.put(x.round() as i32, y.round() as i32, p.ch, p.col.lerp(Rgb(255, 255, 255), 0.3 * (1.0 - k)), k);
        }

        // leaving: everything fades out
        if let Some((_, t0)) = acting {
            f.fade(Rgb(0, 0, 0), 1.0 - smooth(0.5, ACT_SECS, t - t0));
        }
        if let Some(t0) = self.closing {
            f.fade(pal.bg.scale(0.5), 1.0 - smooth(0.0, 0.14, t - t0));
        }
        if t < 0.26 {
            f.fade(pal.bg, 0.35 + 0.65 * open);
        }
    }
}

fn style_for(a: &ui::Args, seed: u64) -> Style {
    match a.get("logo") {
        Some(s) => Style::parse(s).unwrap_or_else(|| die(&format!("unknown logo: {s}"))),
        None => font::PICKED[(seed % font::PICKED.len() as u64) as usize],
    }
}

fn die(m: &str) -> ! {
    eprintln!("forge-powermenu-run: {m}");
    std::process::exit(2)
}

fn dry(a: &ui::Args) -> bool {
    a.has("dry-run") || std::env::var("FORGE_POWERMENU_DRY_RUN").map(|v| v == "1").unwrap_or(false)
}

/// Carry out (or with --dry-run, only report) what was chosen.
fn finish(out: Out, dry_run: bool) {
    let Out::Act(i) = out else { return };
    let cmd = ACTIONS[i].cmd;
    if dry_run {
        println!("simulacro: {} -> {cmd}", ACTIONS[i].label);
        if let Ok(f) = std::env::var("FORGE_POWERMENU_LOG") {
            use std::io::Write;
            if let Ok(mut fh) = std::fs::OpenOptions::new().create(true).append(true).open(f) {
                let _ = writeln!(fh, "{cmd}");
            }
        }
        return;
    }
    // detached, so it outlives this window
    let _ = std::process::Command::new("setsid").args(["-f", "sh", "-c", cmd]).spawn();
}

fn run(a: &ui::Args) {
    let t_start = Instant::now();
    let fps: f32 = a.num("fps", 60.0f32).clamp(10.0, 240.0);
    term::catch_signals();
    let (cols, rows) = term::size().unwrap_or((160, 48));
    let seed = ui::now_seed();
    let mut m = Menu::new(cols, rows, ui::palette(a), style_for(a, seed), seed);
    // the blurred wallpaper: from the cache at once, else made in the background
    let (bw, bh) = (cols as usize, rows as usize * 2);
    let rx = match ui::wallpaper_pixels(bw, bh, true) {
        Some(p) => {
            m.backdrop = Some(p);
            m.backdrop_t = -1.0;
            None
        }
        None => {
            let (tx, rx) = std::sync::mpsc::channel();
            std::thread::spawn(move || {
                let _ = tx.send(ui::wallpaper_pixels(bw, bh, false));
            });
            Some(rx)
        }
    };
    let t = term::Term::open();
    // the window's own margin (kitty's padding) in the menu's darkest colour
    let edge = m.pal.bg.scale(0.6);
    t.write(format!("\x1b]11;#{:02x}{:02x}{:02x}\x07", edge.0, edge.1, edge.2).as_bytes());
    let mut f = Frame::new(cols, rows);
    let mut cv = Canvas::new(cols, rows, Rgb(0, 0, 0));
    let mut diff = term::Diff::new();
    let start = Instant::now();
    let mut first = None;
    // crisp icons through kitty's graphics protocol when the cell size is known
    m.cell = if a.has("no-pictures") { None } else { ui::cell_px() };
    let mut shown: Vec<Option<(u32, i32, i32)>> = vec![None; 5];
    let mut sent = std::collections::HashSet::new();
    let frame = 1.0 / fps;
    let mut next = 0.0f32;
    let out = loop {
        if term::QUIT.load(std::sync::atomic::Ordering::SeqCst) {
            break Out::Quit;
        }
        let now = start.elapsed().as_secs_f32();
        if let Some(rx) = &rx {
            if let Ok(Some(p)) = rx.try_recv() {
                m.backdrop = Some(p);
                m.backdrop_t = now;
            }
        }
        if let Some(o) = m.finished(now) {
            break o;
        }
        m.draw(now, &mut f);
        f.to_canvas(&mut cv);
        t.write(diff.frame(&cv));
        if m.cell.is_some() {
            for i in 0..5 {
                let w = m.want[i];
                if w != shown[i] {
                    let mut out = Vec::new();
                    if let Some((old, _, _)) = shown[i] {
                        out.extend(ui::kitty_hide(old));
                    }
                    if let Some((id, x, y)) = w {
                        if sent.insert(id) {
                            let (pw, ph) = m.pic_size(i);
                            let px = m.pic(id).clone();
                            out.extend(ui::kitty_send(id, pw, ph, &px));
                        }
                        out.extend(ui::kitty_place(id, x, y));
                    }
                    t.write(&out);
                    shown[i] = w;
                }
            }
        }
        if first.is_none() {
            first = Some(t_start.elapsed());
        }
        next += frame;
        if next < now {
            next = now;
        }
        let wait = ((next - start.elapsed().as_secs_f32()) * 1000.0) as i32;
        match ui::read_events(wait) {
            None => break Out::Quit,
            Some(evs) => {
                let now = start.elapsed().as_secs_f32();
                for e in evs {
                    m.handle(e, now);
                }
            }
        }
    };
    t.write(&ui::kitty_clear());
    t.write(b"\x1b]111\x07");
    drop(t);
    if std::env::var_os("FORGE_POWERMENU_TIMING").is_some() {
        eprintln!("first frame after {:.1} ms", first.map(|d| d.as_secs_f32() * 1000.0).unwrap_or(-1.0));
    }
    finish(out, dry(a));
}

/// Scripted input for tests and previews.
fn scripted(m: &Menu, tok: &str) -> Option<Ev> {
    let card = |s: &str| -> Option<(i32, i32)> {
        let i: usize = s.parse().ok()?;
        let c = m.cards.get(i)?;
        Some((c.x + c.w / 2, c.y + c.h / 2))
    };
    Some(match tok {
        "left" => Ev::Left,
        "right" => Ev::Right,
        "tab" => Ev::Tab,
        "enter" => Ev::Enter,
        "esc" => Ev::Esc,
        _ => {
            if let Some(i) = tok.strip_prefix("hover:") {
                let (x, y) = card(i)?;
                Ev::Hover(x, y)
            } else if let Some(i) = tok.strip_prefix("click:") {
                let (x, y) = card(i)?;
                Ev::Click(x, y)
            } else if tok.chars().count() == 1 {
                Ev::Char(tok.chars().next()?)
            } else {
                return None;
            }
        }
    })
}

fn simulate(a: &ui::Args) {
    let cols: i32 = a.num("cols", 200);
    let rows: i32 = a.num("rows", 60);
    let seed = a.num("seed", 1u64);
    let mut m = Menu::new(cols, rows, ui::palette(a), style_for(a, seed), seed);
    let steps = ui::script(a.get("keys").unwrap_or(""), a.num("gap", 0.4f32));
    let mut f = Frame::new(cols, rows);
    let dt = 1.0 / 30.0;
    let mut t = 0.0f32;
    let mut k = 0;
    let t0 = Instant::now();
    let mut frames = 0;
    let end = steps.last().map(|s| s.0).unwrap_or(0.0) + 3.0;
    let out = loop {
        while k < steps.len() && steps[k].0 <= t {
            if let Some(e) = scripted(&m, &steps[k].1) {
                m.handle(e, t);
            }
            k += 1;
        }
        if let Some(o) = m.finished(t) {
            break o;
        }
        if t > end {
            break Out::Quit;
        }
        m.draw(t, &mut f);
        frames += 1;
        t += dt;
    };
    let ms = t0.elapsed().as_secs_f32() * 1000.0 / frames.max(1) as f32;
    // the screen as text, for tests: the labels must show
    if a.has("print") {
        for y in 0..f.h {
            let line: String = (0..f.w).map(|x| f.ch[(y * f.w + x) as usize]).collect();
            println!("{}", line.trim_end());
        }
    }
    eprintln!("{frames} frames, {ms:.2} ms per frame");
    match out {
        Out::Quit => println!("cerrado sin hacer nada"),
        o => finish(o, true),
    }
}

fn record(a: &ui::Args) {
    let out = a.pos.get(1).cloned().unwrap_or_else(|| die("record: OUT.mp4 or OUT.png"));
    let fps: f32 = a.num("fps", 30.0f32);
    let screen = a.wh("screen").unwrap_or((3440, 1440));
    // kitty's 12 pt at 96 dpi
    let px: f32 = a.num("font-px", 16.0f32);
    let mut rec = ui::Recorder::new(&out, screen, px, fps, a.wh("size")).unwrap_or_else(|e| die(&e));
    let (cols, rows) = (rec.cols, rec.rows);
    let seed = a.num("seed", 3u64);
    let mut m = Menu::new(cols, rows, ui::palette(a), style_for(a, seed), seed);
    m.backdrop = ui::wallpaper_pixels(cols as usize, rows as usize * 2, false);
    m.backdrop_t = -1.0;
    if !a.has("no-pictures") {
        m.cell = Some((rec.r.cw, rec.r.chh));
    }
    let steps = ui::script(a.get("keys").unwrap_or(""), a.num("gap", 0.6f32));
    let at: f32 = a.num("at", 0.0f32);
    let seconds: f32 = a.num("seconds", steps.last().map(|s| s.0).unwrap_or(1.0) + 1.5);
    let mut f = Frame::new(cols, rows);
    let dt = 1.0 / fps;
    let (mut t, mut k) = (0.0f32, 0);
    let png = out.ends_with(".png");
    loop {
        while k < steps.len() && steps[k].0 <= t {
            if let Some(e) = scripted(&m, &steps[k].1) {
                m.handle(e, t);
            }
            k += 1;
        }
        let done = m.finished(t).is_some();
        m.draw(t, &mut f);
        let mut pics: Vec<(i32, i32, usize, usize, Vec<u8>)> = Vec::new();
        if m.cell.is_some() {
            for i in 0..5 {
                if let Some((id, x, y)) = m.want[i] {
                    let (pw, ph) = m.pic_size(i);
                    pics.push((x, y, pw, ph, m.pic(id).clone()));
                }
            }
        }
        let refs: Vec<(i32, i32, usize, usize, &[u8])> = pics.iter().map(|p| (p.0, p.1, p.2, p.3, p.4.as_slice())).collect();
        if t >= at && (!rec.frame_with(&f, &refs) || png) {
            break;
        }
        t += dt;
        if done || t > seconds {
            break;
        }
    }
    if !rec.finish() {
        die("ffmpeg failed");
    }
    eprintln!("{out}: {cols}x{rows} cells");
}

fn main() {
    let a = ui::Args::parse(&["dry-run", "no-palette", "print", "help", "no-pictures"]);
    if a.has("help") {
        println!("{}", include_str!("powermenu.rs").lines().take_while(|l| l.starts_with("//!")).map(|l| l.trim_start_matches("//!").strip_prefix(' ').unwrap_or("")).collect::<Vec<_>>().join("\n"));
        return;
    }
    match a.pos.first().map(|s| s.as_str()) {
        Some("simulate") => simulate(&a),
        Some("record") => record(&a),
        None | Some("run") => run(&a),
        Some(x) => die(&format!("unknown command: {x}")),
    }
}
