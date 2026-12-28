//! forge-lock-run: the lock screen. It locks the session (Wayland
//! ext-session-lock-v1, one lock surface per screen) and shows the
//! screensaver on it; any key or mouse movement brings up the password
//! prompt, checked through PAM (service "forge-lock").
//!
//!   forge-lock-run [--logo NAME[,NAME...]|elegidos|aleatorio] [--fps N]
//!
//! Exit status: 0 unlocked, 2 the compositor refused the lock (another
//! lock screen is running), anything else a failure: the session stays
//! locked and forge-lock starts hyprlock in its place.
//!
//! FORGE_LOCK_READY=FILE is created once the session is locked.
//! FORGE_LOCK_DEBUG=1 reports what happens on stderr (tests).

#![allow(dead_code)]

mod art;
mod canvas;
mod font;
mod fx;
mod lockui;
mod palette;
mod pam;
mod picked;
mod raster;
mod show;
mod util;

use canvas::{Canvas, Cell};
use lockui::{Key, Mode, Ui};
use smithay_client_toolkit::{
    compositor::{CompositorHandler, CompositorState, FrameCallbackData},
    delegate_dispatch2, delegate_registry,
    output::{OutputHandler, OutputState},
    reexports::{
        calloop::{
            channel,
            timer::{TimeoutAction, Timer},
            EventLoop, LoopHandle,
        },
        calloop_wayland_source::WaylandSource,
    },
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    seat::{
        keyboard::{KeyEvent, KeyboardHandler, Keysym, Modifiers, RawModifiers},
        pointer::{PointerEvent, PointerEventKind, PointerHandler},
        Capability, SeatHandler, SeatState,
    },
    session_lock::{SessionLock, SessionLockHandler, SessionLockState, SessionLockSurface, SessionLockSurfaceConfigure},
    shm::{
        slot::{Buffer, SlotPool},
        Shm, ShmHandler,
    },
};
use std::time::{Duration, Instant};
use util::Rgb;
use wayland_client::{
    globals::registry_queue_init,
    protocol::{wl_keyboard, wl_output, wl_pointer, wl_seat, wl_shm, wl_surface},
    Connection, QueueHandle,
};

const DEFAULT_FONT: &str = "/run/current-system/sw/share/X11/fonts/CaskaydiaCoveNerdFontMono-Regular.ttf";
/// the same cell size as the screensaver's terminal (kitty, 13 pt)
const FONT_PX: f32 = 17.33;

fn debug() -> bool {
    std::env::var_os("FORGE_LOCK_DEBUG").is_some()
}

static T0: std::sync::OnceLock<Instant> = std::sync::OnceLock::new();

macro_rules! say {
    ($($t:tt)*) => {
        if debug() {
            eprintln!("{} [{:.2}]", format!($($t)*), T0.get_or_init(Instant::now).elapsed().as_secs_f32());
        }
    };
}

/// One screen: its lock surface, its own show, two buffers.
struct Surf {
    output: wl_output::WlOutput,
    lock: SessionLockSurface,
    size: (u32, u32),
    cols: i32,
    rows: i32,
    /// margins (pixels) round the cell grid
    ox: usize,
    oy: usize,
    show: Option<show::Show>,
    cv: Canvas,
    pool: Option<SlotPool>,
    /// buffers with the cells they hold now (empty: draw all)
    bufs: Vec<(Buffer, Vec<Cell>)>,
    last: f32,
    waiting: bool,
    frames: u64,
    seed: u64,
}

struct App {
    conn: Connection,
    handle: LoopHandle<'static, App>,
    compositor: CompositorState,
    outputs: OutputState,
    registry: RegistryState,
    seats: SeatState,
    shm: Shm,
    lock_state: SessionLockState,
    lock: Option<SessionLock>,
    surfs: Vec<Surf>,
    keyboard: Option<wl_keyboard::WlKeyboard>,
    pointer: Option<wl_pointer::WlPointer>,
    raster: raster::Raster,
    ui: Ui,
    start: Instant,
    pal: palette::Palette,
    styles: Vec<font::Style>,
    fps: f32,
    user: String,
    auth: channel::Sender<bool>,
    locked: bool,
    exit: Option<i32>,
    total_frames: u64,
}

impl App {
    fn now(&self) -> f32 {
        self.start.elapsed().as_secs_f32()
    }

    fn add_surface(&mut self, output: &wl_output::WlOutput, qh: &QueueHandle<App>) {
        let Some(lock) = &self.lock else { return };
        if self.surfs.iter().any(|s| &s.output == output) {
            return;
        }
        let surface = self.compositor.create_surface(qh);
        let ls = lock.create_lock_surface(surface, output, qh);
        let seed = self.start.elapsed().as_nanos() as u64 ^ (self.surfs.len() as u64 * 7919) ^ std::process::id() as u64;
        self.surfs.push(Surf {
            output: output.clone(),
            lock: ls,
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
            frames: 0,
            seed,
        });
    }

    fn unlock(&mut self) {
        if let Some(lock) = self.lock.take() {
            lock.unlock();
            let _ = self.conn.roundtrip();
        }
        say!("unlocked");
        self.exit = Some(0);
    }

    /// Draw the next frame on screen `i` and ask for the one after.
    fn draw(&mut self, i: usize, qh: &QueueHandle<App>) {
        let now = self.now();
        self.ui.tick(now);
        if self.ui.mode == Mode::Unlocked {
            return;
        }
        let alpha = self.ui.prompt_alpha(now);
        let (cw, chh) = (self.raster.cw, self.raster.chh);
        let s = &mut self.surfs[i];
        if s.size.0 == 0 {
            return;
        }
        let (w, h) = (s.size.0 as usize, s.size.1 as usize);
        let stride = w * 4;
        let dt = (now - s.last).clamp(0.0, 0.1);
        s.last = now;
        if let Some(show) = &mut s.show {
            show.frame(now, dt, &mut s.cv);
        }
        if alpha > 0.0 {
            prompt(&mut s.cv, &self.pal, &self.ui, now, alpha, &self.user);
        }
        let pool = s.pool.get_or_insert_with(|| SlotPool::new(w * h * 4 * 2, &self.shm).expect("shm pool"));
        // a buffer the compositor is not reading
        let mut pick = None;
        for (k, (b, _)) in s.bufs.iter().enumerate() {
            if b.canvas(pool).is_some() {
                pick = Some(k);
                break;
            }
        }
        if pick.is_none() && s.bufs.len() < 2 {
            let (b, _) = pool.create_buffer(w as i32, h as i32, stride as i32, wl_shm::Format::Xrgb8888).expect("buffer");
            s.bufs.push((b, Vec::new()));
            pick = Some(s.bufs.len() - 1);
        }
        let surface = s.lock.wl_surface().clone();
        let Some(k) = pick else {
            // both still on screen: try again at the next frame
            surface.frame(qh, FrameCallbackData(surface.clone()));
            surface.commit();
            s.waiting = true;
            return;
        };
        let (buf, held) = &mut s.bufs[k];
        let canvas = buf.canvas(pool).expect("free buffer");
        let full = held.len() != s.cv.cells.len();
        if full {
            // the margins round the grid, then every cell
            let bg = s.cv.bg;
            let px = [bg.2, bg.1, bg.0, 255];
            canvas.chunks_exact_mut(4).for_each(|p| p.copy_from_slice(&px));
            *held = vec![Cell { ch: '\0', fg: Rgb(0, 0, 0), bg: Rgb(0, 0, 0) }; s.cv.cells.len()];
        }
        let cols = s.cols as usize;
        for y in 0..s.rows as usize {
            let (mut x0, mut x1) = (usize::MAX, 0);
            for x in 0..cols {
                let c = s.cv.cells[y * cols + x];
                if held[y * cols + x] == c {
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
        buf.attach_to(&surface).expect("attach");
        surface.frame(qh, FrameCallbackData(surface.clone()));
        surface.commit();
        s.waiting = true;
        s.frames += 1;
        self.total_frames += 1;
        if self.total_frames % 300 == 0 {
            say!("frames {}", self.total_frames);
        }
    }

    /// The compositor is ready for screen `i`: draw now, or later to keep
    /// to the frame rate. A screen that is off sends no such calls, so
    /// nothing is drawn while the screens sleep.
    fn ready(&mut self, i: usize, qh: &QueueHandle<App>) {
        self.surfs[i].waiting = false;
        let wait = self.surfs[i].last + 1.0 / self.fps - self.now();
        if wait <= 0.002 {
            self.draw(i, qh);
            return;
        }
        let surface = self.surfs[i].lock.wl_surface().clone();
        let qh = qh.clone();
        let _ = self.handle.insert_source(Timer::from_duration(Duration::from_secs_f32(wait)), move |_, _, app| {
            if let Some(i) = app.surfs.iter().position(|s| s.lock.wl_surface() == &surface) {
                if !app.surfs[i].waiting {
                    app.draw(i, &qh);
                }
            }
            TimeoutAction::Drop
        });
    }
}

/// The prompt over the dimmed scene: the time, the date, the user, the
/// password field and a message.
fn prompt(cv: &mut Canvas, pal: &palette::Palette, ui: &Ui, now: f32, alpha: f32, user: &str) {
    cv.fade(1.0 - 0.84 * alpha);
    let (cols, rows) = (cv.w, cv.h);
    let at = show::epoch();
    let n = show::local_time(at);
    let content = font::Content::Clock { hh: n.hh, mm: n.mm, date: font::date_es(n.wday, n.mday, n.mon) };
    let clock = font::build(&content, font::Style::Bloque, cols, rows, (cols as f32 / 2.0, rows as f32 * 0.30, cols as f32 * 0.42, rows as f32 * 0.24));
    for g in &clock.glyphs {
        let col = |r: font::Role| match r {
            font::Role::Face if g.small => Some(pal.text.lerp(pal.dim, 0.3)),
            font::Role::Face => Some(pal.text.lerp(pal.main, 0.25 + 0.5 * g.gy)),
            font::Role::Shade => Some(pal.shade.lerp(pal.bg, 0.3)),
            font::Role::None => None,
        };
        let Some(fg) = col(g.fg) else { continue };
        let Some(c) = cv.at(g.x, g.y) else { continue };
        let bg = col(g.bg).unwrap_or(c.bg);
        c.ch = g.ch;
        c.fg = c.bg.lerp(fg, alpha);
        c.bg = c.bg.lerp(bg, alpha);
    }
    // the field: a pill of half blocks, red after a wrong password and
    // pulsing while the password is checked
    let fw = 44.min(cols - 4);
    let fx = (cols - fw) / 2;
    let fy = (rows as f32 * 0.66) as i32;
    let failed = matches!(ui.mode, Mode::Failed { .. });
    let panel = match ui.mode {
        Mode::Failed { .. } => pal.bg.lerp(pal.red, 0.38),
        Mode::Checking => pal.bg.lerp(pal.main, 0.16 + 0.12 * (now * 5.0).sin().abs()),
        _ => pal.bg.lerp(pal.text, 0.12),
    };
    // a short shake after a wrong password
    let shake = match ui.mode {
        Mode::Failed { until } => {
            let t = now - (until - (2.0 * ui.fails as f32).min(10.0));
            if t < 0.4 {
                ((t * 40.0).sin() * 2.0 * (1.0 - t / 0.4)).round() as i32
            } else {
                0
            }
        }
        _ => 0,
    };
    let put = |cv: &mut Canvas, x: i32, y: i32, ch: char, fg: Rgb, bg: Option<Rgb>| {
        if let Some(c) = cv.at(x + shake, y) {
            c.ch = ch;
            c.fg = c.bg.lerp(fg, alpha);
            if let Some(b) = bg {
                c.bg = c.bg.lerp(b, alpha);
            }
        }
    };
    for x in fx..fx + fw {
        put(cv, x, fy - 1, '▄', panel, None);
        put(cv, x, fy, ' ', panel, Some(panel));
        put(cv, x, fy + 1, '▀', panel, None);
    }
    put(cv, fx - 1, fy, '▐', panel, None);
    put(cv, fx + fw, fy, '▌', panel, None);
    // inside: dots, the placeholder or what is going on
    let text: (String, Rgb) = match ui.mode {
        Mode::Checking => ("comprobando...".into(), pal.text.lerp(pal.bg, 0.3)),
        _ if ui.len() > 0 => {
            let n = ui.len().min((fw as usize - 4) / 2);
            (vec!["●"; n].join(" "), pal.text)
        }
        _ => ("Contraseña".into(), pal.text.lerp(pal.bg, 0.5)),
    };
    let tl = text.0.chars().count() as i32;
    for (k, ch) in text.0.chars().enumerate() {
        put(cv, cols / 2 - tl / 2 + k as i32, fy, ch, text.1, Some(panel));
    }
    // above: who; below: why it did not open, Caps Lock
    let who = user.to_string();
    let wl = who.chars().count() as i32;
    for (k, ch) in who.chars().enumerate() {
        put(cv, cols / 2 - wl / 2 + k as i32, fy - 3, ch, pal.text.lerp(pal.bg, 0.25), None);
    }
    let mut lines: Vec<(String, Rgb)> = Vec::new();
    if failed || ui.fails > 0 && ui.mode != Mode::Checking && ui.len() == 0 {
        lines.push((format!("Contraseña incorrecta ({})", ui.fails), pal.red));
    }
    if ui.caps {
        lines.push(("Bloq Mayús activado".into(), pal.yellow));
    }
    for (j, (l, c)) in lines.iter().enumerate() {
        let ll = l.chars().count() as i32;
        for (k, ch) in l.chars().enumerate() {
            put(cv, cols / 2 - ll / 2 + k as i32, fy + 3 + j as i32 * 2, ch, *c, None);
        }
    }
}

fn arg(name: &str) -> Option<String> {
    let mut it = std::env::args().skip(1);
    while let Some(a) = it.next() {
        if a == format!("--{name}") {
            return it.next();
        }
    }
    None
}

fn main() {
    let styles: Vec<font::Style> = match arg("logo").as_deref() {
        None | Some("elegidos") => font::PICKED.to_vec(),
        Some("aleatorio") | Some("random") => font::STYLES.iter().map(|s| s.1).collect(),
        Some(s) => s.split(',').filter_map(font::Style::parse).collect(),
    };
    let styles = if styles.is_empty() { font::PICKED.to_vec() } else { styles };
    let fps: f32 = arg("fps").and_then(|f| f.parse().ok()).unwrap_or(30.0f32).clamp(5.0, 144.0);
    let font_path = std::env::var("FORGE_SCREENSAVER_FONT").unwrap_or_else(|_| DEFAULT_FONT.to_string());
    let raster = match raster::Raster::new(&font_path, FONT_PX, 0, 0) {
        Ok(r) => r,
        Err(e) => {
            eprintln!("forge-lock-run: {e}");
            std::process::exit(1);
        }
    };

    let conn = match Connection::connect_to_env() {
        Ok(c) => c,
        Err(e) => {
            eprintln!("forge-lock-run: no Wayland display: {e}");
            std::process::exit(1);
        }
    };
    let (globals, mut queue) = registry_queue_init(&conn).expect("registry");
    let qh: QueueHandle<App> = queue.handle();
    let mut event_loop: EventLoop<App> = EventLoop::try_new().expect("event loop");
    let (auth_tx, auth_rx) = channel::channel::<bool>();

    let mut app = App {
        conn: conn.clone(),
        handle: event_loop.handle(),
        compositor: CompositorState::bind(&globals, &qh).expect("wl_compositor"),
        outputs: OutputState::new(&globals, &qh),
        registry: RegistryState::new(&globals),
        seats: SeatState::new(&globals, &qh),
        shm: Shm::bind(&globals, &qh).expect("wl_shm"),
        lock_state: SessionLockState::new(&globals, &qh),
        lock: None,
        surfs: Vec::new(),
        keyboard: None,
        pointer: None,
        raster,
        ui: Ui::new(),
        start: Instant::now(),
        pal: palette::Palette::load(),
        styles,
        fps,
        user: pam::user_name().unwrap_or_default(),
        auth: auth_tx,
        locked: false,
        exit: None,
        total_frames: 0,
    };

    // lock first; nothing is drawn before the compositor has locked
    app.lock = match app.lock_state.lock(&qh) {
        Ok(l) => Some(l),
        Err(e) => {
            eprintln!("forge-lock-run: the compositor cannot lock sessions: {e:?}");
            std::process::exit(2);
        }
    };
    // learn the screens, then give each one its lock surface
    queue.roundtrip(&mut app).expect("roundtrip");
    let outs: Vec<_> = app.outputs.outputs().collect();
    for o in &outs {
        app.add_surface(o, &qh);
    }
    queue.roundtrip(&mut app).expect("roundtrip");

    event_loop
        .handle()
        .insert_source(auth_rx, |ev, _, app: &mut App| {
            if let channel::Event::Msg(ok) = ev {
                let now = app.now();
                say!("auth {}", if ok { "ok" } else { "failed" });
                app.ui.result(now, ok);
                if app.ui.mode == Mode::Unlocked {
                    app.unlock();
                }
            }
        })
        .expect("auth channel");
    WaylandSource::new(conn.clone(), queue).insert(event_loop.handle()).expect("wayland source");

    loop {
        if let Some(code) = app.exit {
            std::process::exit(code);
        }
        if event_loop.dispatch(Duration::from_millis(500), &mut app).is_err() {
            // lost the compositor: the session stays locked (it was locked
            // by us); forge-lock decides what comes next
            std::process::exit(1);
        }
    }
}

impl SessionLockHandler for App {
    fn locked(&mut self, _: &Connection, _: &QueueHandle<Self>, _: SessionLock) {
        self.locked = true;
        say!("locked");
        if let Ok(p) = std::env::var("FORGE_LOCK_READY") {
            let _ = std::fs::write(p, "locked\n");
        }
    }

    fn finished(&mut self, _: &Connection, _: &QueueHandle<Self>, _: SessionLock) {
        if self.locked {
            // the compositor ended the lock itself
            say!("lock finished");
            self.exit = Some(0);
        } else {
            eprintln!("forge-lock-run: the session could not be locked (another lock screen?)");
            self.exit = Some(2);
        }
    }

    fn configure(&mut self, _: &Connection, qh: &QueueHandle<Self>, surface: SessionLockSurface, cfg: SessionLockSurfaceConfigure, _: u32) {
        let Some(i) = self.surfs.iter().position(|s| s.lock.wl_surface() == surface.wl_surface()) else { return };
        let (w, h) = cfg.new_size;
        let (cw, chh) = (self.raster.cw as u32, self.raster.chh as u32);
        let now = self.now();
        let s = &mut self.surfs[i];
        if s.size != (w, h) {
            s.size = (w, h);
            s.cols = (w / cw).max(1) as i32;
            s.rows = (h / chh).max(1) as i32;
            s.ox = ((w - s.cols as u32 * cw) / 2) as usize;
            s.oy = ((h - s.rows as u32 * chh) / 2) as usize;
            s.cv = Canvas::new(s.cols, s.rows, self.pal.bg);
            s.pool = None;
            s.bufs.clear();
            let opts = show::Opts {
                style: self.styles[0],
                styles: self.styles.clone(),
                only: None,
                kind: None,
                seed: s.seed,
                clock_base: None,
                palette: self.pal.clone(),
            };
            match &mut s.show {
                Some(sh) => sh.resize(s.cols, s.rows, now),
                None => s.show = Some(show::Show::new(s.cols, s.rows, opts, now)),
            }
            say!("surface {}x{} ({}x{} cells)", w, h, s.cols, s.rows);
        }
        self.draw(i, qh);
    }
}

impl CompositorHandler for App {
    fn scale_factor_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: i32) {}
    fn transform_changed(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_surface::WlSurface, _: wl_output::Transform) {}
    fn frame(&mut self, _: &Connection, qh: &QueueHandle<Self>, surface: &wl_surface::WlSurface, _: u32) {
        if let Some(i) = self.surfs.iter().position(|s| s.lock.wl_surface() == surface) {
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
        // a screen plugged in while locked gets its lock surface too
        if self.lock.is_some() {
            say!("new output");
            self.add_surface(&output, qh);
        }
    }
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn output_destroyed(&mut self, _: &Connection, _: &QueueHandle<Self>, output: wl_output::WlOutput) {
        self.surfs.retain(|s| s.output != output);
    }
}

impl SeatHandler for App {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seats
    }
    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
    fn new_capability(&mut self, _: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat, cap: Capability) {
        if cap == Capability::Keyboard && self.keyboard.is_none() {
            self.keyboard = self.seats.get_keyboard(qh, &seat, None).ok();
        }
        if cap == Capability::Pointer && self.pointer.is_none() {
            self.pointer = self.seats.get_pointer(qh, &seat).ok();
        }
    }
    fn remove_capability(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat, cap: Capability) {
        if cap == Capability::Keyboard {
            if let Some(k) = self.keyboard.take() {
                k.release();
            }
        }
        if cap == Capability::Pointer {
            if let Some(p) = self.pointer.take() {
                p.release();
            }
        }
    }
    fn remove_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
}

impl KeyboardHandler for App {
    fn enter(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: &wl_surface::WlSurface, _: u32, _: &[u32], _: &[Keysym]) {}
    fn leave(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: &wl_surface::WlSurface, _: u32) {}
    fn press_key(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: u32, ev: KeyEvent) {
        let now = self.now();
        let key = match ev.keysym {
            Keysym::Return | Keysym::KP_Enter => Key::Enter,
            Keysym::BackSpace => Key::Backspace,
            Keysym::Escape => Key::Escape,
            _ => match ev.utf8 {
                Some(t) if !t.is_empty() && !t.chars().any(|c| c.is_control()) => Key::Text(t),
                _ => Key::Other,
            },
        };
        let before = self.ui.mode;
        if let Some(pw) = self.ui.key(now, key) {
            say!("checking");
            let tx = self.auth.clone();
            std::thread::spawn(move || {
                let _ = tx.send(pam::check(pw));
            });
        }
        if before == Mode::Saver && self.ui.mode != Mode::Saver {
            say!("prompt");
        }
    }
    fn repeat_key(&mut self, conn: &Connection, qh: &QueueHandle<Self>, kb: &wl_keyboard::WlKeyboard, serial: u32, ev: KeyEvent) {
        self.press_key(conn, qh, kb, serial, ev);
    }
    fn release_key(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: u32, _: KeyEvent) {}
    fn update_modifiers(&mut self, _: &Connection, _: &QueueHandle<Self>, _: &wl_keyboard::WlKeyboard, _: u32, m: Modifiers, _: RawModifiers, _: u32) {
        self.ui.caps = m.caps_lock;
    }
}

impl PointerHandler for App {
    fn pointer_frame(&mut self, _: &Connection, _: &QueueHandle<Self>, pointer: &wl_pointer::WlPointer, events: &[PointerEvent]) {
        // no pointer over the lock screen
        for e in events {
            if let PointerEventKind::Enter { serial } = e.kind {
                pointer.set_cursor(serial, None, 0, 0);
            }
        }
        let now = self.now();
        // the first moments: a hand still on the mouse after locking
        if now < 0.6 {
            return;
        }
        if events.iter().any(|e| matches!(e.kind, PointerEventKind::Motion { .. } | PointerEventKind::Press { .. } | PointerEventKind::Axis { .. })) {
            let before = self.ui.mode;
            self.ui.activity(now);
            if before == Mode::Saver && self.ui.mode != Mode::Saver {
                say!("prompt");
            }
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
    registry_handlers![OutputState, SeatState];
}

delegate_registry!(App);
delegate_dispatch2!(App);
