//! forge-layer-run: the screensaver's scenes on the desktop itself, drawn
//! on Wayland layer surfaces (no window, never takes the keyboard or mouse).
//!
//!   forge-layer-run intro [--logo NAMES] [--effect NAME] [--seconds S]
//!       the login intro: a logo forms on every screen, then fades into the
//!       desktop (overlay layer; it ends by itself after a few seconds)
//!   forge-layer-run wall --effect NAME [--lettering none|logo|clock]
//!       [--logo NAMES] [--fps N] [--speed X] [--output NAME]
//!       [--look BRIGHT,CONTRAST,SAT,TINT,AMOUNT]
//!       an animated wallpaper (background layer, one screen)
//!   forge-layer-run trans --from RAW --to RAW --size WxH [--style grano|barrido]
//!       [--seconds S] [--output NAME]
//!       a wallpaper change: the old picture (raw BGRA at the screen's size)
//!       goes over to the new one; it stays until SIGUSR1 says the new one is
//!       under it (or 3 s), then goes; with --record OUT.mp4 a preview
//!       instead, without any screen
//!
//! FORGE_LAYER_READY=FILE is created once the first frame is on screen.

#![allow(dead_code)]

mod art;
mod canvas;
mod font;
mod fx;
mod palette;
mod picked;
mod raster;
mod show;
mod util;

use canvas::{Canvas, Cell};
use smithay_client_toolkit::{
    compositor::{CompositorHandler, CompositorState, FrameCallbackData},
    delegate_dispatch2, delegate_registry,
    output::{OutputHandler, OutputState},
    reexports::calloop::{
        timer::{TimeoutAction, Timer},
        EventLoop, LoopHandle,
    },
    reexports::calloop_wayland_source::WaylandSource,
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    shell::{
        wlr_layer::{Anchor, KeyboardInteractivity, Layer, LayerShell, LayerShellHandler, LayerSurface, LayerSurfaceConfigure},
        WaylandSurface,
    },
    shm::{
        slot::{Buffer, SlotPool},
        Shm, ShmHandler,
    },
};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};
use util::{clamp01, hash, hf, smooth, Rgb};
use wayland_client::{
    globals::registry_queue_init,
    protocol::{wl_output, wl_shm, wl_surface},
    Connection, QueueHandle,
};

const DEFAULT_FONT: &str = "/run/current-system/sw/share/X11/fonts/CaskaydiaCoveNerdFontMono-Regular.ttf";
const FONT_PX: f32 = 17.33;
/// a wallpaper starts its scene again now and then (time stays precise)
const WALL_RESTART: f32 = 2.0 * 3600.0;

static UNDER_READY: AtomicBool = AtomicBool::new(false);

extern "C" fn on_usr1(_: libc::c_int) {
    UNDER_READY.store(true, Ordering::SeqCst);
}

fn die(msg: &str) -> ! {
    eprintln!("forge-layer-run: {msg}");
    std::process::exit(1);
}

struct Args {
    mode: String,
    kv: std::collections::HashMap<String, String>,
}

impl Args {
    fn parse() -> Args {
        let mut it = std::env::args().skip(1);
        let mode = it.next().unwrap_or_default();
        let mut kv = std::collections::HashMap::new();
        while let Some(a) = it.next() {
            if let Some(k) = a.strip_prefix("--") {
                kv.insert(k.to_string(), it.next().unwrap_or_default());
            }
        }
        Args { mode, kv }
    }
    fn get(&self, k: &str) -> Option<&str> {
        self.kv.get(k).map(|s| s.as_str())
    }
    fn num(&self, k: &str, d: f32) -> f32 {
        self.get(k).and_then(|v| v.parse().ok()).unwrap_or(d)
    }
}

#[derive(Clone, Copy, PartialEq)]
enum Mode {
    Intro,
    Wall,
    Trans,
}

/// Picture adjustments of a wallpaper (the picker's look settings), on
/// every colour drawn.
#[derive(Clone, Copy, Default)]
struct Look {
    bright: f32,
    contrast: f32,
    sat: f32,
    tint: Option<Rgb>,
    amount: f32,
}

impl Look {
    fn parse(s: &str) -> Look {
        let p: Vec<&str> = s.split(|c: char| c == ',' || c.is_whitespace()).filter(|x| !x.is_empty()).collect();
        let n = |i: usize| p.get(i).and_then(|v| v.parse::<f32>().ok()).unwrap_or(0.0);
        Look { bright: n(0), contrast: n(1), sat: n(2), tint: p.get(3).and_then(|v| Rgb::hex(&format!("#{v}"))), amount: n(4) }
    }
    fn is_plain(&self) -> bool {
        self.bright == 0.0 && self.contrast == 0.0 && self.sat == 0.0 && (self.tint.is_none() || self.amount == 0.0)
    }
    fn apply(&self, c: Rgb) -> Rgb {
        let mut f = c.f().map(|v| v / 255.0);
        if self.bright != 0.0 || self.contrast != 0.0 {
            // as ImageMagick's -brightness-contrast: a line through mid grey
            let b = self.bright / 100.0;
            let k = ((self.contrast / 100.0 + 1.0) * std::f32::consts::FRAC_PI_4).tan().max(0.0);
            f = f.map(|v| ((v - 0.5) * k + 0.5 + b * 0.5).clamp(0.0, 1.0));
        }
        if self.sat != 0.0 {
            let l = 0.299 * f[0] + 0.587 * f[1] + 0.114 * f[2];
            let k = 1.0 + self.sat / 100.0;
            f = f.map(|v| (l + (v - l) * k).clamp(0.0, 1.0));
        }
        let mut out = Rgb::from_f(f.map(|v| v * 255.0));
        if let Some(t) = self.tint {
            out = out.lerp(t, self.amount / 100.0);
        }
        out
    }
}

/// The two pictures of a wallpaper change.
struct Pics {
    w: usize,
    h: usize,
    from: Vec<u8>,
    to: Vec<u8>,
    style: Style,
    len: f32,
}

#[derive(Clone, Copy, PartialEq)]
enum Style {
    /// the old picture breaks into a fine grain that settles as the new one
    Grano,
    /// a soft line of fine characters sweeps across
    Barrido,
}

struct Surf {
    output: wl_output::WlOutput,
    layer: LayerSurface,
    size: (u32, u32),
    cols: i32,
    rows: i32,
    ox: usize,
    oy: usize,
    show: Option<show::Show>,
    cv: Canvas,
    pool: Option<SlotPool>,
    /// buffers with what each cell holds now (scenes: the cell; a change:
    /// a state code)
    bufs: Vec<(Buffer, Vec<Cell>, Vec<u16>)>,
    last: f32,
    waiting: bool,
    seed: u64,
    /// the intro's last opaque frame, faded out
    still: Option<Vec<u8>>,
}

struct App {
    mode: Mode,
    handle: LoopHandle<'static, App>,
    compositor: CompositorState,
    outputs: OutputState,
    registry: RegistryState,
    shm: Shm,
    layer_shell: LayerShell,
    surfs: Vec<Surf>,
    raster: raster::Raster,
    start: Instant,
    pal: palette::Palette,
    pal_stamp: Option<std::time::SystemTime>,
    styles: Vec<font::Style>,
    effect: String,
    lettering: show::Lettering,
    fps: f32,
    speed: f32,
    look: Look,
    only_output: Option<String>,
    intro_len: f32,
    pics: Option<Pics>,
    /// when the change finished (it then waits for the picture under it)
    done_at: Option<f32>,
    ready_file: Option<String>,
    exit: Option<i32>,
    frames: u64,
}

const INTRO_FADE: f32 = 0.45;

impl App {
    fn now(&self) -> f32 {
        self.start.elapsed().as_secs_f32()
    }

    fn wants(&self, output: &wl_output::WlOutput) -> bool {
        match &self.only_output {
            None => true,
            Some(n) => self.outputs.info(output).and_then(|i| i.name).as_deref() == Some(n.as_str()),
        }
    }

    fn add_surface(&mut self, output: &wl_output::WlOutput, qh: &QueueHandle<App>) {
        if self.surfs.iter().any(|s| &s.output == output) || !self.wants(output) {
            return;
        }
        // one screen for a wallpaper or a change: the first that fits
        if self.mode != Mode::Intro && !self.surfs.is_empty() {
            return;
        }
        let surface = self.compositor.create_surface(qh);
        let (layer, ns) = match self.mode {
            Mode::Intro => (Layer::Overlay, "forge-intro"),
            Mode::Wall => (Layer::Background, "forge-asciiwall"),
            Mode::Trans => (Layer::Background, "forge-walltrans"),
        };
        let ls = self.layer_shell.create_layer_surface(qh, surface, layer, Some(ns), Some(output));
        ls.set_anchor(Anchor::TOP | Anchor::BOTTOM | Anchor::LEFT | Anchor::RIGHT);
        ls.set_exclusive_zone(-1);
        ls.set_keyboard_interactivity(KeyboardInteractivity::None);
        ls.set_size(0, 0);
        // clicks go through to whatever is underneath
        if let Ok(region) = smithay_client_toolkit::compositor::Region::new(&self.compositor) {
            ls.wl_surface().set_input_region(Some(region.wl_region()));
        }
        ls.commit();
        let seed = self.start.elapsed().as_nanos() as u64 ^ std::process::id() as u64 ^ (self.surfs.len() as u64 * 7919);
        self.surfs.push(Surf {
            output: output.clone(),
            layer: ls,
            size: (0, 0),
            cols: 0,
            rows: 0,
            ox: 0,
            oy: 0,
            show: None,
            cv: Canvas::new(1, 1, self.pal.bg),
            pool: None,
            bufs: Vec::new(),
            last: 0.0,
            waiting: false,
            seed,
            still: None,
        });
    }

    fn new_show(&self, cols: i32, rows: i32, seed: u64, now: f32) -> Option<show::Show> {
        let opts = show::Opts {
            style: self.styles[(seed as usize) % self.styles.len()],
            styles: self.styles.clone(),
            only: Some(self.effect.clone()),
            kind: None,
            seed,
            clock_base: None,
            palette: self.pal.clone(),
        };
        let tm = match self.mode {
            Mode::Intro => fx::Tm { enter: self.intro_len * 0.55, hold: self.intro_len + 5.0, len: self.intro_len + 6.0 },
            _ => fx::Tm { enter: 8.0, hold: WALL_RESTART, len: WALL_RESTART + 0.01 },
        };
        show::Show::fixed(cols, rows, opts, &self.effect, self.lettering, tm, now)
    }

    /// The wallpaper follows the colours of the theme when they change.
    fn check_palette(&mut self, now: f32) {
        let stamp = theme_stamp();
        if stamp == self.pal_stamp {
            return;
        }
        self.pal_stamp = stamp;
        self.pal = palette::Palette::load();
        for i in 0..self.surfs.len() {
            let (c, r, seed) = (self.surfs[i].cols, self.surfs[i].rows, self.surfs[i].seed);
            if c > 0 {
                self.surfs[i].show = self.new_show(c, r, seed, now);
            }
        }
    }

    fn draw(&mut self, i: usize, qh: &QueueHandle<App>) {
        let now = self.now();
        if self.exit.is_some() {
            return;
        }
        if self.surfs[i].size.0 == 0 {
            return;
        }
        match self.mode {
            Mode::Trans => self.draw_trans(i, qh, now),
            _ => self.draw_scene(i, qh, now),
        }
    }

    /// A buffer the compositor is not reading (two at most).
    fn free_buffer(s: &mut Surf, shm: &Shm, format: wl_shm::Format) -> Option<usize> {
        let (w, h) = (s.size.0 as usize, s.size.1 as usize);
        let pool = s.pool.get_or_insert_with(|| SlotPool::new(w * h * 4 * 2, shm).expect("shm pool"));
        for (k, (b, _, _)) in s.bufs.iter().enumerate() {
            if b.canvas(pool).is_some() {
                return Some(k);
            }
        }
        if s.bufs.len() < 2 {
            let (b, _) = pool.create_buffer(w as i32, h as i32, (w * 4) as i32, format).expect("buffer");
            s.bufs.push((b, Vec::new(), Vec::new()));
            return Some(s.bufs.len() - 1);
        }
        None
    }

    fn present(&mut self, i: usize, k: usize, qh: &QueueHandle<App>) {
        let s = &mut self.surfs[i];
        let surface = s.layer.wl_surface().clone();
        s.bufs[k].0.attach_to(&surface).expect("attach");
        surface.frame(qh, FrameCallbackData(surface.clone()));
        surface.commit();
        s.waiting = true;
        self.frames += 1;
        if self.frames == 1 {
            if std::env::var_os("FORGE_LAYER_DEBUG").is_some() {
                eprintln!("first frame at {:.2} s", self.now());
            }
            if let Some(f) = &self.ready_file {
                let _ = std::fs::write(f, "ready\n");
            }
        }
    }

    fn retry(&mut self, i: usize, qh: &QueueHandle<App>) {
        let s = &mut self.surfs[i];
        let surface = s.layer.wl_surface().clone();
        surface.frame(qh, FrameCallbackData(surface.clone()));
        surface.commit();
        s.waiting = true;
    }

    fn draw_scene(&mut self, i: usize, qh: &QueueHandle<App>, now: f32) {
        let intro = self.mode == Mode::Intro;
        if intro && now >= self.intro_len + INTRO_FADE {
            self.exit = Some(0);
            return;
        }
        if self.mode == Mode::Wall && i == 0 && self.frames % 40 == 0 {
            self.check_palette(now);
        }
        let format = if intro { wl_shm::Format::Argb8888 } else { wl_shm::Format::Xrgb8888 };
        let (cw, chh) = (self.raster.cw, self.raster.chh);
        let fading = intro && now >= self.intro_len;
        let Some(k) = Self::free_buffer(&mut self.surfs[i], &self.shm, format) else {
            self.retry(i, qh);
            return;
        };
        let look = self.look;
        let speed = self.speed;
        let s = &mut self.surfs[i];
        let (w, h) = (s.size.0 as usize, s.size.1 as usize);
        let stride = w * 4;
        let pool = s.pool.as_mut().unwrap();
        let (buf, held, _) = &mut s.bufs[k];
        let canvas = buf.canvas(pool).expect("free buffer");
        let surface = s.layer.wl_surface().clone();
        if fading {
            // the last frame, fading out (premultiplied alpha)
            if s.still.is_none() {
                s.still = Some(canvas.to_vec());
            }
            let a = 1.0 - smooth(0.0, 1.0, (now - self.intro_len) / INTRO_FADE);
            let m = (a * 256.0) as u32;
            let still = s.still.as_ref().unwrap();
            for (d, o) in canvas.iter_mut().zip(still.iter()) {
                *d = ((*o as u32 * m) >> 8) as u8;
            }
            held.clear();
            surface.damage_buffer(0, 0, w as i32, h as i32);
        } else {
            let t = now * speed;
            let dt = ((now - s.last) * speed).clamp(0.0, 0.1);
            s.last = now;
            if let Some(show) = &mut s.show {
                show.frame(t, dt, &mut s.cv);
            }
            if !look.is_plain() {
                for c in s.cv.cells.iter_mut() {
                    c.fg = look.apply(c.fg);
                    c.bg = look.apply(c.bg);
                }
            }
            let full = held.len() != s.cv.cells.len();
            if full {
                let bg = s.cv.bg;
                let px = [bg.2, bg.1, bg.0, 255];
                canvas.chunks_exact_mut(4).for_each(|p| p.copy_from_slice(&px));
                *held = vec![Cell { ch: '\0', fg: Rgb(0, 0, 0), bg: Rgb(0, 0, 0) }; s.cv.cells.len()];
            }
            let cols = s.cols as usize;
            // a wallpaper skips changes too small to see (a slow glow moves
            // a whole sky by a shade or two each frame)
            let tol = if intro { 0 } else { 3 };
            let near = |a: Rgb, b: Rgb| (a.0 as i32 - b.0 as i32).abs() <= tol && (a.1 as i32 - b.1 as i32).abs() <= tol && (a.2 as i32 - b.2 as i32).abs() <= tol;
            for y in 0..s.rows as usize {
                let (mut x0, mut x1) = (usize::MAX, 0);
                for x in 0..cols {
                    let c = s.cv.cells[y * cols + x];
                    let h = held[y * cols + x];
                    if h == c || (h.ch == c.ch && near(h.fg, c.fg) && near(h.bg, c.bg)) {
                        continue;
                    }
                    held[y * cols + x] = c;
                    self.raster.blit(c, canvas, stride, s.ox + x * cw, s.oy + y * chh);
                    x0 = x0.min(x);
                    x1 = x;
                }
                if x0 <= x1 && !full {
                    surface.damage_buffer((s.ox + x0 * cw) as i32, (s.oy + y * chh) as i32, ((x1 - x0 + 1) * cw) as i32, chh as i32);
                }
            }
            if full {
                surface.damage_buffer(0, 0, w as i32, h as i32);
            }
        }
        self.present(i, k, qh);
    }

    /// One frame of a wallpaper change, worked out per cell: the old
    /// picture, the new one, or the new one with a fine glyph over it.
    fn draw_trans(&mut self, i: usize, qh: &QueueHandle<App>, now: f32) {
        let pics = self.pics.as_ref().unwrap();
        let p = clamp01(now / pics.len);
        if p >= 1.0 && self.done_at.is_none() {
            self.done_at = Some(now);
            if std::env::var_os("FORGE_LAYER_DEBUG").is_some() {
                eprintln!("change done at {now:.2} s after {} frames", self.frames);
            }
        }
        if let Some(d) = self.done_at {
            // the new picture is under it (or should long be): go
            if UNDER_READY.load(Ordering::SeqCst) && now - d > 0.12 || now - d > 3.0 {
                self.exit = Some(0);
                return;
            }
        }
        let Some(k) = Self::free_buffer(&mut self.surfs[i], &self.shm, wl_shm::Format::Xrgb8888) else {
            self.retry(i, qh);
            return;
        };
        let glyph_col = self.pal.text.lerp(self.pal.main, 0.35);
        let s = &mut self.surfs[i];
        let (w, h) = (s.size.0 as usize, s.size.1 as usize);
        let pics = self.pics.as_ref().unwrap();
        if (pics.w, pics.h) != (w, h) {
            self.exit = Some(1);
            return;
        }
        let pool = s.pool.as_mut().unwrap();
        let (buf, _, held) = &mut s.bufs[k];
        let canvas = buf.canvas(pool).expect("free buffer");
        let surface = s.layer.wl_surface().clone();
        paint_trans(&mut self.raster, pics, p, glyph_col, canvas, held, |x, y, w, h| surface.damage_buffer(x, y, w, h));
        self.present(i, k, qh);
    }

    fn ready(&mut self, i: usize, qh: &QueueHandle<App>) {
        self.surfs[i].waiting = false;
        let wait = self.surfs[i].last + 1.0 / self.fps - self.now();
        if self.mode == Mode::Trans || wait <= 0.002 {
            self.draw(i, qh);
            return;
        }
        let surface = self.surfs[i].layer.wl_surface().clone();
        let qh = qh.clone();
        let _ = self.handle.insert_source(Timer::from_duration(Duration::from_secs_f32(wait)), move |_, _, app| {
            if let Some(i) = app.surfs.iter().position(|s| s.layer.wl_surface() == &surface) {
                if !app.surfs[i].waiting {
                    app.draw(i, &qh);
                }
            }
            TimeoutAction::Drop
        });
    }
}

/// One frame of a wallpaper change at progress `p` into `canvas` (BGRA,
/// the pictures' size), redrawing only the cells whose state changed since
/// `held`; `damage` gets each changed span.
fn paint_trans(raster: &mut raster::Raster, pics: &Pics, p: f32, glyph_col: Rgb, canvas: &mut [u8], held: &mut Vec<u16>, mut damage: impl FnMut(i32, i32, i32, i32)) {
    let (w, h) = (pics.w, pics.h);
    let (cw, chh) = (raster.cw, raster.chh);
    let stride = w * 4;
    let (cols, rows) = (w.div_ceil(cw), h.div_ceil(chh));
    if held.len() != cols * rows {
        *held = vec![u16::MAX; cols * rows];
    }
    const GL: [char; 4] = ['·', '•', '.', '╱'];
    for cy in 0..rows {
        let (mut x0, mut x1) = (usize::MAX, 0);
        for cx in 0..cols {
            let code = trans_state(pics.style, p, cx as i32, cy as i32, cols as f32);
            if held[cy * cols + cx] == code {
                continue;
            }
            held[cy * cols + cx] = code;
            let (px0, py0) = (cx * cw, cy * chh);
            let (ww, hh) = (cw.min(w - px0), chh.min(h - py0));
            let mix = (code & 63) as u32;
            for y in py0..py0 + hh {
                let o = y * stride + px0 * 4;
                let (d, a, b) = (&mut canvas[o..o + ww * 4], &pics.from[o..o + ww * 4], &pics.to[o..o + ww * 4]);
                match mix {
                    0 => d.copy_from_slice(a),
                    32 => d.copy_from_slice(b),
                    m => {
                        for ((d, a), b) in d.iter_mut().zip(a).zip(b) {
                            *d = ((*a as u32 * (32 - m) + *b as u32 * m) >> 5) as u8;
                        }
                    }
                }
            }
            let ga = (code >> 8) & 15;
            if ga > 0 {
                // a fine glyph over the picture: which one, how strong
                let g = GL[((code >> 6) & 3) as usize];
                raster.blit_over(g, glyph_col, ga as f32 / 15.0 * 0.6, canvas, stride, px0, py0, ww, hh);
            }
            x0 = x0.min(cx);
            x1 = cx;
        }
        if x0 <= x1 {
            let px = x0 * cw;
            damage(px as i32, (cy * chh) as i32, (((x1 + 1) * cw).min(w) - px) as i32, chh as i32);
        }
    }
}

/// A preview of a wallpaper change without any screen: frames at 60 a
/// second (with a moment of each picture around it) to ffmpeg.
fn record_trans(pics: &Pics, raster: &mut raster::Raster, glyph_col: Rgb, out: &str) {
    let (w, h) = (pics.w, pics.h);
    let mut ff = std::process::Command::new("ffmpeg")
        .args(["-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", &format!("{w}x{h}"), "-r", "60", "-i", "-"])
        .args(["-vf", "scale=1720:-2:flags=lanczos", "-c:v", "libx264", "-preset", "medium", "-crf", "24", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out])
        .stdin(std::process::Stdio::piped())
        .spawn()
        .unwrap_or_else(|e| die(&format!("ffmpeg: {e}")));
    let mut stdin = ff.stdin.take().unwrap();
    let mut canvas = pics.from.clone();
    let mut held = Vec::new();
    use std::io::Write;
    let n = (pics.len * 60.0).round() as usize;
    for f in 0..(30 + n + 45) {
        let p = clamp01((f as f32 - 30.0) / n as f32);
        paint_trans(raster, pics, p, glyph_col, &mut canvas, &mut held, |_, _, _, _| {});
        if stdin.write_all(&canvas).is_err() {
            break;
        }
    }
    drop(stdin);
    if !ff.wait().map(|s| s.success()).unwrap_or(false) {
        die("ffmpeg failed");
    }
}

/// What a cell of a wallpaper change shows at progress `p` (0..1), as a
/// code: bits 0-5 how much of the new picture (0..32), bits 6-7 a glyph,
/// bits 8-11 its strength (0: none).
fn trans_state(style: Style, p: f32, x: i32, y: i32, cols: f32) -> u16 {
    let code = |mix: f32, g: u32, a: f32| -> u16 {
        let m = (clamp01(mix) * 32.0).round() as u16;
        let a = (clamp01(a) * 15.0).round() as u16;
        if a == 0 {
            m
        } else {
            m | ((g as u16 & 3) << 6) | (a << 8)
        }
    };
    match style {
        Style::Grano => {
            // the whole picture dissolves softly into the new one while a
            // sparse grain of fine dots glints and goes out
            let mix = smooth(0.12, 0.88, p);
            let mut a = 0.0;
            if hf(x, y, 21) < 0.09 {
                let t0 = 0.05 + 0.6 * hf(x, y, 22);
                let q = (p - t0) / 0.32;
                if (0.0..1.0).contains(&q) {
                    a = (q * std::f32::consts::PI).sin();
                }
            }
            code(mix, hash(x, y, 23) % 2, a)
        }
        Style::Barrido => {
            // a slightly slanted soft front; behind it a short trail of fine
            // characters fading out
            let band = 9.0;
            let front = -band + util::ease_io(p) * (cols + band * 2.0 + 14.0);
            let d = front - (x as f32 + y as f32 * 0.22);
            if d <= 0.0 {
                0
            } else if d < band {
                let k = d / band;
                let a = if hf(x, y, 5) < 0.55 * (1.0 - k) { (1.0 - k).powf(1.4) } else { 0.0 };
                code(smooth(0.0, 1.0, k), if d < 1.5 { 3 } else { hash(x, y, 9) % 2 }, a)
            } else {
                32
            }
        }
    }
}

fn theme_stamp() -> Option<std::time::SystemTime> {
    let cfg = std::env::var("XDG_CONFIG_HOME").unwrap_or_else(|_| format!("{}/.config", std::env::var("HOME").unwrap_or_default()));
    std::fs::metadata(format!("{cfg}/kitty/theme.conf")).and_then(|m| m.modified()).ok()
}

fn read_raw(path: &str, len: usize) -> Vec<u8> {
    let v = std::fs::read(path).unwrap_or_else(|e| die(&format!("{path}: {e}")));
    if v.len() != len {
        die(&format!("{path}: {} bytes, not {len}", v.len()));
    }
    v
}

fn main() {
    let a = Args::parse();
    let mode = match a.mode.as_str() {
        "intro" => Mode::Intro,
        "wall" => Mode::Wall,
        "trans" => Mode::Trans,
        _ => {
            println!("{}", include_str!("layer.rs").lines().take_while(|l| l.starts_with("//!")).map(|l| l.trim_start_matches("//!").strip_prefix(' ').unwrap_or("")).collect::<Vec<_>>().join("\n"));
            std::process::exit(2);
        }
    };
    // never stays: the intro and a change end by themselves even if no frame
    // is ever drawn
    if mode != Mode::Wall {
        unsafe { libc::alarm(if mode == Mode::Intro { 6 } else { 5 }) };
    }
    unsafe { libc::signal(libc::SIGUSR1, on_usr1 as *const () as libc::sighandler_t) };
    let styles: Vec<font::Style> = match a.get("logo") {
        None | Some("elegidos") => font::PICKED.to_vec(),
        Some("aleatorio") => font::STYLES.iter().map(|s| s.1).collect(),
        Some(s) => s.split(',').filter_map(font::Style::parse).collect(),
    };
    let styles = if styles.is_empty() { font::PICKED.to_vec() } else { styles };
    let effect = a.get("effect").unwrap_or("disolver").to_string();
    if mode != Mode::Trans && !fx::LIST.iter().any(|(n, _)| *n == effect) {
        die(&format!("unknown effect {effect}"));
    }
    let lettering = match (mode, a.get("lettering")) {
        (Mode::Intro, _) => show::Lettering::Logo,
        (_, Some("logo")) => show::Lettering::Logo,
        (_, Some("clock")) => show::Lettering::Clock,
        _ => show::Lettering::None,
    };
    let pics = (mode == Mode::Trans).then(|| {
        let (w, h) = a
            .get("size")
            .and_then(|s| s.split_once('x'))
            .and_then(|(w, h)| Some((w.parse::<usize>().ok()?, h.parse::<usize>().ok()?)))
            .unwrap_or_else(|| die("--size WxH"));
        let style = if a.get("style") == Some("barrido") { Style::Barrido } else { Style::Grano };
        Pics {
            w,
            h,
            from: read_raw(a.get("from").unwrap_or_else(|| die("--from")), w * h * 4),
            to: read_raw(a.get("to").unwrap_or_else(|| die("--to")), w * h * 4),
            style,
            len: a.num("seconds", 0.8).clamp(0.3, 2.0),
        }
    });
    let font_path = std::env::var("FORGE_SCREENSAVER_FONT").unwrap_or_else(|_| DEFAULT_FONT.to_string());
    let mut raster = raster::Raster::new(&font_path, FONT_PX, 0, 0).unwrap_or_else(|e| die(&e));
    if let (Some(pics), Some(out)) = (&pics, a.get("record")) {
        let pal = palette::Palette::load();
        record_trans(pics, &mut raster, pal.text.lerp(pal.main, 0.35), out);
        return;
    }
    let conn = Connection::connect_to_env().unwrap_or_else(|e| die(&format!("no Wayland display: {e}")));
    let (globals, mut queue) = registry_queue_init(&conn).unwrap_or_else(|e| die(&format!("registry: {e}")));
    let qh: QueueHandle<App> = queue.handle();
    let mut event_loop: EventLoop<App> = EventLoop::try_new().expect("event loop");
    let fps = match mode {
        Mode::Intro => 60.0,
        Mode::Wall => a.num("fps", 20.0).clamp(5.0, 60.0),
        Mode::Trans => 60.0,
    };
    let mut app = App {
        mode,
        handle: event_loop.handle(),
        compositor: CompositorState::bind(&globals, &qh).unwrap_or_else(|_| die("no wl_compositor")),
        outputs: OutputState::new(&globals, &qh),
        registry: RegistryState::new(&globals),
        shm: Shm::bind(&globals, &qh).unwrap_or_else(|_| die("no wl_shm")),
        layer_shell: LayerShell::bind(&globals, &qh).unwrap_or_else(|_| die("no layer shell")),
        surfs: Vec::new(),
        raster,
        start: Instant::now(),
        pal: palette::Palette::load(),
        pal_stamp: theme_stamp(),
        styles,
        effect,
        lettering,
        fps,
        speed: a.num("speed", 1.0).clamp(0.25, 4.0),
        look: Look::parse(a.get("look").unwrap_or("")),
        only_output: a.get("output").filter(|o| !o.is_empty()).map(String::from),
        intro_len: a.num("seconds", 2.0).clamp(1.0, 4.0),
        pics,
        done_at: None,
        ready_file: std::env::var("FORGE_LAYER_READY").ok(),
        exit: None,
        frames: 0,
    };
    queue.roundtrip(&mut app).unwrap_or_else(|e| die(&format!("roundtrip: {e}")));
    let outs: Vec<_> = app.outputs.outputs().collect();
    for o in &outs {
        app.add_surface(o, &qh);
    }
    if app.surfs.is_empty() {
        die("no screen to draw on");
    }
    WaylandSource::new(conn.clone(), queue).insert(event_loop.handle()).expect("wayland source");
    loop {
        if let Some(code) = app.exit {
            if std::env::var_os("FORGE_LAYER_DEBUG").is_some() {
                eprintln!("frames {} in {:.2} s", app.frames, app.now());
            }
            app.surfs.clear();
            let _ = conn.flush();
            std::process::exit(code);
        }
        if event_loop.dispatch(Duration::from_millis(100), &mut app).is_err() {
            std::process::exit(1);
        }
        // a change that is over waits for the signal without frames
        if app.mode == Mode::Trans && app.done_at.is_some() {
            let now = app.now();
            let d = app.done_at.unwrap();
            if UNDER_READY.load(Ordering::SeqCst) && now - d > 0.12 || now - d > 3.0 {
                app.exit = Some(0);
            }
        }
    }
}

impl LayerShellHandler for App {
    fn closed(&mut self, _: &Connection, _: &QueueHandle<Self>, layer: &LayerSurface) {
        self.surfs.retain(|s| &s.layer != layer);
        if self.surfs.is_empty() {
            self.exit = Some(0);
        }
    }

    fn configure(&mut self, _: &Connection, qh: &QueueHandle<Self>, layer: &LayerSurface, cfg: LayerSurfaceConfigure, _: u32) {
        let Some(i) = self.surfs.iter().position(|s| &s.layer == layer) else { return };
        let (w, h) = cfg.new_size;
        if w == 0 || h == 0 {
            return;
        }
        let (cw, chh) = (self.raster.cw as u32, self.raster.chh as u32);
        let now = self.now();
        if self.surfs[i].size != (w, h) {
            let cols = (w / cw).max(1) as i32;
            let rows = (h / chh).max(1) as i32;
            let seed = self.surfs[i].seed;
            let show = if self.mode == Mode::Trans { None } else { self.new_show(cols, rows, seed, now) };
            let s = &mut self.surfs[i];
            s.size = (w, h);
            s.cols = cols;
            s.rows = rows;
            s.ox = ((w - cols as u32 * cw) / 2) as usize;
            s.oy = ((h - rows as u32 * chh) / 2) as usize;
            s.cv = Canvas::new(cols, rows, self.pal.bg);
            s.pool = None;
            s.bufs.clear();
            s.show = show;
        }
        if !self.surfs[i].waiting {
            self.draw(i, qh);
        }
    }
}

impl CompositorHandler for App {
    fn scale_factor_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: i32) {}
    fn transform_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: wl_output::Transform) {}
    fn frame(&mut self, _: &Connection, qh: &QueueHandle<Self>, surface: &wl_surface::WlSurface, _: u32) {
        if let Some(i) = self.surfs.iter().position(|s| s.layer.wl_surface() == surface) {
            self.ready(i, qh);
        }
    }
    fn surface_enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
    fn surface_leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: &wl_output::WlOutput) {}
}

impl OutputHandler for App {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.outputs
    }
    fn new_output(&mut self, _: &Connection, qh: &QueueHandle<Self>, output: wl_output::WlOutput) {
        if self.mode == Mode::Intro && self.frames > 0 {
            return;
        }
        self.add_surface(&output, qh);
    }
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, output: wl_output::WlOutput) {
        self.surfs.retain(|s| s.output != output);
        if self.surfs.is_empty() {
            self.exit = Some(0);
        }
    }
}

impl ShmHandler for App {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

impl ProvidesRegistryState for App {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry
    }
    registry_handlers![OutputState];
}

delegate_registry!(App);
delegate_dispatch2!(App);
