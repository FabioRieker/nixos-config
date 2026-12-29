//! forge-ascii: small text-mode pieces of the desktop, drawn like the
//! screensaver (its logos, its palette from the wallpaper).
//!
//!   forge-ascii logo [--max-width W] [--max-height H] [--logo NAME] [--json]
//!       an ElSeto logo that fits (a different chosen one each time); --json
//!       gives the lines as coloured pieces (Neovim's dashboard)
//!   forge-ascii header [--pid-file FILE]
//!       the system monitor's header: a small logo, the time and the uptime;
//!       ends when the process in FILE (btop) has gone
//!   forge-ascii atajos [FILE] [--hold] [--print] [--cols C --rows R]
//!       the keyboard shortcuts, grouped, from `hyprctl binds -j` turned into
//!       lines of "modmask<TAB>key<TAB>description<TAB>submap" (FILE or stdin);
//!       any key closes it; with --hold keys pass by and it ends when the
//!       file given by --until-file appears (Super let go), or after a minute
//!   forge-ascii flash [--seconds S] [--area X,Y,W,H]
//!       a light sweep of blocks over this (see-through) terminal, or only
//!       over the area given in pixels
//!   forge-ascii thumb IN OUT.png [--cols C]
//!       a picture redrawn in half blocks inside a frame (notifications)
//!   forge-ascii record-atajos OUT.png|OUT.mp4 FILE [--screen WxH] [--font-px PX] [--still]
//!       a headless picture of the shortcuts overlay
//!   forge-ascii record-sysmon OUT.png BTOP.ansi --cols C --rows R [--head N]
//!       a headless picture of the system monitor: the header over what
//!       btop wrote to a terminal of C x R cells (BTOP.ansi)

#![allow(dead_code)]

include!("shared.rs");
mod ui;
mod atajos5;

use canvas::Canvas;
use font::{Content, Role, Style, Text};
use palette::Palette;
use std::io::Write;
use std::time::Instant;
use ui::{Ev, Frame};
use util::*;

fn die(m: &str) -> ! {
    eprintln!("forge-ascii: {m}");
    std::process::exit(2)
}

/// The chosen logos that fit in `maxw` x `maxh` cells, one picked by `seed`;
/// the stroke lettering if none of them fits.
fn fitting_logo(maxw: i32, maxh: i32, want: Option<&str>, seed: u64) -> Text {
    let try_style = |s: Style| {
        let t = font::build(&Content::Logo, s, maxw + 40, maxh + 40, ((maxw + 40) as f32 / 2.0, (maxh + 40) as f32 / 2.0, maxw as f32, maxh as f32));
        (t.width() <= maxw && t.height() <= maxh && !t.glyphs.is_empty()).then_some(t)
    };
    if let Some(n) = want {
        if let Some(t) = Style::parse(n).and_then(try_style) {
            return t;
        }
    }
    let fits: Vec<Text> = font::PICKED.iter().filter_map(|&s| try_style(s)).collect();
    let n = fits.len();
    if n > 0 {
        return fits.into_iter().nth((seed % n as u64) as usize).unwrap();
    }
    for s in [Style::Bloque, Style::Contorno] {
        if let Some(t) = try_style(s) {
            return t;
        }
    }
    font::build(&Content::Logo, Style::Bloque, maxw, maxh, (maxw as f32 / 2.0, maxh as f32 / 2.0, maxw as f32, maxh as f32))
}

/// The logo as rows of (character, role) from its top-left corner.
fn logo_grid(t: &Text) -> Vec<Vec<(char, Role)>> {
    let (w, h) = (t.width(), t.height());
    let mut g = vec![vec![(' ', Role::None); w as usize]; h as usize];
    for gl in &t.glyphs {
        let (x, y) = (gl.x - t.x0, gl.y - t.y0);
        if x >= 0 && y >= 0 && x < w && y < h {
            g[y as usize][x as usize] = (gl.ch, gl.fg);
        }
    }
    // no empty rows at the ends
    while g.last().is_some_and(|r| r.iter().all(|c| c.0 == ' ')) {
        g.pop();
    }
    while g.first().is_some_and(|r| r.iter().all(|c| c.0 == ' ')) {
        g.remove(0);
    }
    g
}

fn hex(c: Rgb) -> String {
    format!("#{:02x}{:02x}{:02x}", c.0, c.1, c.2)
}

fn json_str(s: &str) -> String {
    let mut o = String::from("\"");
    for c in s.chars() {
        match c {
            '"' => o.push_str("\\\""),
            '\\' => o.push_str("\\\\"),
            c if (c as u32) < 0x20 => o.push_str(&format!("\\u{:04x}", c as u32)),
            c => o.push(c),
        }
    }
    o.push('"');
    o
}

fn logo(a: &ui::Args) {
    let t = fitting_logo(a.num("max-width", 60), a.num("max-height", 10), a.get("logo"), a.num("seed", ui::now_seed()));
    let g = logo_grid(&t);
    if !a.has("json") {
        for r in &g {
            let s: String = r.iter().map(|c| c.0).collect();
            println!("{}", s.trim_end());
        }
        return;
    }
    let pal = ui::palette(a);
    let n = g.len().max(1);
    let face: Vec<String> = (0..n).map(|y| json_str(&hex(pal.main.lerp(pal.second, y as f32 / n as f32 * 0.9)))).collect();
    let mut lines = Vec::new();
    for r in &g {
        // runs of the same role: "f" face, "s" shade, " " blank
        let mut runs: Vec<(String, char)> = Vec::new();
        for &(ch, role) in r {
            let k = match role {
                Role::Face => 'f',
                Role::Shade => 's',
                Role::None => ' ',
            };
            let k = if ch == ' ' { ' ' } else { k };
            match runs.last_mut() {
                Some(l) if l.1 == k => l.0.push(ch),
                _ => runs.push((ch.to_string(), k)),
            }
        }
        let parts: Vec<String> = runs.iter().map(|(s, k)| format!("[{},\"{}\"]", json_str(s), k)).collect();
        lines.push(format!("[{}]", parts.join(",")));
    }
    let shade = pal.shade.lerp(pal.second.lerp(pal.bg, 0.7), 0.3);
    println!("{{\"face\":[{}],\"shade\":{},\"width\":{},\"lines\":[{}]}}", face.join(","), json_str(&hex(shade)), t.width(), lines.join(","));
}

// ---------------------------------------------------------------------------
// the system monitor's header

fn local_now() -> (u32, u32, u32, u32, u32, u32) {
    unsafe {
        let t = libc::time(std::ptr::null_mut());
        let mut tm: libc::tm = std::mem::zeroed();
        libc::localtime_r(&t, &mut tm);
        (tm.tm_hour as u32, tm.tm_min as u32, tm.tm_sec as u32, tm.tm_wday as u32, tm.tm_mday as u32, tm.tm_mon as u32)
    }
}

fn uptime_es() -> String {
    let s: f64 = std::fs::read_to_string("/proc/uptime").ok().and_then(|s| s.split_whitespace().next()?.parse().ok()).unwrap_or(0.0);
    let m = (s / 60.0) as u64;
    let (d, h, mi) = (m / 1440, (m / 60) % 24, m % 60);
    match (d, h) {
        (0, 0) => format!("encendido hace {mi} min"),
        (0, _) => format!("encendido hace {h} h {mi:02} min"),
        _ => format!("encendido hace {d} d {h} h"),
    }
}

fn alive(pid_file: &Option<String>) -> bool {
    let Some(f) = pid_file else { return true };
    match std::fs::read_to_string(f).ok().and_then(|s| s.trim().parse::<i32>().ok()) {
        Some(p) => unsafe { libc::kill(p, 0) == 0 },
        // not written yet: give it a moment
        None => true,
    }
}

fn draw_header(f: &mut Frame, pal: &Palette, logo: &Text, t: f32) {
    f.fill(pal.bg);
    // see-through like the terminal: the frame's background is left out
    let lg = logo_grid(logo);
    // at least a row clear above it: the window's edge never cuts it
    let oy = ((f.h - lg.len() as i32) / 2).max(1);
    let n = lg.len().max(1) as f32;
    // text held to at least 4.5:1 against the dark glass
    let face = pal.main.readable(pal.bg, 7.0);
    let soft = pal.dim.lerp(pal.text, 0.55).readable(pal.bg, 4.6);
    for (y, r) in lg.iter().enumerate() {
        for (x, &(ch, role)) in r.iter().enumerate() {
            let c = match role {
                Role::Face => face.lerp(pal.second.readable(pal.bg, 6.0), y as f32 / n * 0.6),
                Role::Shade => pal.shade.lerp(face, 0.25),
                Role::None => continue,
            };
            f.put(3 + x as i32, oy + y as i32, ch, c, smooth(0.0, 0.25, t));
        }
    }
    let (hh, mm, ss, wd, md, mo) = local_now();
    let clock = format!("{hh:02}:{mm:02}:{ss:02}");
    // the screensaver's date is letter-spaced; words are three spaces apart
    let date = font::date_es(wd, md, mo).split("   ").map(|w| w.replace(' ', "")).collect::<Vec<_>>().join(" ").to_lowercase();
    let right = f.w - 3;
    let y0 = (f.h - 3).max(0) / 2;
    f.text(right - clock.chars().count() as i32, y0, &clock, face, 1.0);
    f.text(right - date.chars().count() as i32, y0 + 1, &date, pal.text.readable(pal.bg, 7.0), 1.0);
    let up = uptime_es();
    f.text(right - up.chars().count() as i32, y0 + 2, &up, soft, 1.0);
    let title = "Monitor del sistema";
    let lw = lg.first().map(|r| r.len()).unwrap_or(0) as i32;
    let tx = (3 + lw + 6).max(f.w / 2 - title.chars().count() as i32 / 2);
    f.text(tx, f.h / 2 - 1, title, pal.text.readable(pal.bg, 10.0), 1.0);
    let hint = "q salir · Esc menú · f filtrar · 1-4 paneles";
    f.text(tx, f.h / 2, hint, soft, 1.0);
}

/// Cells whose colour is the frame background are written with the
/// terminal's default background, so the window stays see-through there.
fn write_clear(f: &Frame, clear: Rgb, out: &mut Vec<u8>) {
    out.clear();
    out.extend_from_slice(b"\x1b[?2026h\x1b[H");
    for y in 0..f.h {
        let _ = write!(out, "\x1b[{};1H", y + 1);
        for x in 0..f.w {
            let i = (y * f.w + x) as usize;
            let bg = f.top[i].lerp(f.bot[i], 0.5);
            let ch = f.ch[i];
            if bg == clear {
                out.extend_from_slice(b"\x1b[49m");
            } else {
                let _ = write!(out, "\x1b[48;2;{};{};{}m", bg.0, bg.1, bg.2);
            }
            if ch == ' ' {
                out.push(b' ');
            } else {
                let c = f.fg[i];
                let _ = write!(out, "\x1b[38;2;{};{};{}m", c.0, c.1, c.2);
                let mut b = [0u8; 4];
                out.extend_from_slice(ch.encode_utf8(&mut b).as_bytes());
            }
        }
    }
    out.extend_from_slice(b"\x1b[0m\x1b[?2026l");
}

fn header(a: &ui::Args) {
    term::catch_signals();
    let pal = ui::palette(a);
    let pid_file = a.get("pid-file").map(String::from);
    let t = term::Term::open();
    let start = Instant::now();
    let (mut cols, mut rows) = (0, 0);
    let mut logo = None;
    let mut f = Frame::new(1, 1);
    let mut buf = Vec::new();
    let mut last = String::new();
    loop {
        if term::QUIT.load(std::sync::atomic::Ordering::SeqCst) || !alive(&pid_file) {
            break;
        }
        let (c, r) = term::size().unwrap_or((120, 4));
        if (c, r) != (cols, rows) {
            (cols, rows) = (c, r);
            logo = Some(fitting_logo((cols / 3).clamp(10, 72), (rows - 3).clamp(1, 7), a.get("logo").or(Some("delta")), ui::now_seed()));
            f = Frame::new(cols, rows);
            last.clear();
        }
        let now = start.elapsed().as_secs_f32();
        draw_header(&mut f, &pal, logo.as_ref().unwrap(), now);
        write_clear(&f, pal.bg, &mut buf);
        // only when something changed (the clock ticks once a second)
        let key = format!("{:?}{}", local_now(), (now * 10.0).min(4.0) as i32);
        if key != last {
            t.write(&buf);
            last = key;
        }
        if ui::read_events(if now < 0.4 { 30 } else { 250 }).is_none() {
            break;
        }
    }
}

// ---------------------------------------------------------------------------
// the keyboard shortcuts

struct Bind {
    keys: String,
    desc: String,
    group: &'static str,
}

const GROUPS: [&str; 8] = ["Ventanas", "Escritorios", "Apps", "Menús", "Sistema", "Audio y multimedia", "Capturas", "Fondos y tema"];

fn mods_es(m: u32) -> String {
    let mut v = Vec::new();
    for (bit, n) in [(64, "Super"), (4, "Ctrl"), (8, "Alt"), (1, "Mayús")] {
        if m & bit != 0 {
            v.push(n);
        }
    }
    v.join("+")
}

fn key_es(k: &str) -> String {
    let l = k.to_lowercase();
    match l.as_str() {
        "left" => "←".into(),
        "right" => "→".into(),
        "up" => "↑".into(),
        "down" => "↓".into(),
        "space" => "Espacio".into(),
        "tab" => "Tab".into(),
        "delete" => "Supr".into(),
        "escape" => "Esc".into(),
        "return" => "Intro".into(),
        "print" => "Impr".into(),
        "comma" => ",".into(),
        "period" => ".".into(),
        "slash" => "/".into(),
        "grave" => "º".into(),
        "mouse:272" => "clic izq.".into(),
        "mouse:273" => "clic der.".into(),
        "mouse_down" => "rueda ↓".into(),
        "mouse_up" => "rueda ↑".into(),
        _ if l.starts_with("xf86audio") => format!("tecla {}", &k[9..]),
        _ if l.starts_with("xf86") => k[4..].to_string(),
        _ if k.chars().count() == 1 => k.to_uppercase(),
        _ => k.to_string(),
    }
}

/// Spanish for the descriptions (the rest stays as written).
fn desc_es(d: &str) -> String {
    const T: &[(&str, &str)] = &[
        ("close focused window", "cerrar ventana"),
        ("kill focused window", "forzar cierre de la ventana"),
        ("toggle float true", "ventana flotante"),
        ("toggle pin", "fijar ventana encima"),
        ("toggle group", "agrupar ventanas"),
        ("toggle split", "cambiar división"),
        ("cycle fullscreen", "pantalla completa"),
        ("set a window’s pseudotiling state", "pseudo-mosaico"),
        ("lock session", "bloquear"),
        ("logout menu", "menú de apagado"),
        ("exit hyprland session", "salir de la sesión"),
        ("overview of every window", "vista de todas las ventanas"),
        ("switch", "cambiar de ventana"),
        ("focus left", "foco a la izquierda"),
        ("focus right", "foco a la derecha"),
        ("focus up", "foco arriba"),
        ("focus down", "foco abajo"),
        ("drag window", "mover ventana"),
        ("resize window", "redimensionar ventana"),
        ("hold to resize window", "mantener: redimensionar"),
        ("hold to move window", "mantener: mover"),
        ("resize window left", "estrechar"),
        ("resize window right", "ensanchar"),
        ("resize window up", "acortar"),
        ("resize window down", "alargar"),
        ("change active group backwards", "grupo anterior"),
        ("change active group forwards", "grupo siguiente"),
        ("hide waybar", "ocultar la barra"),
        ("terminal emulator", "terminal"),
        ("file explorer", "archivos"),
        ("browser", "navegador"),
        ("drop-down terminal", "terminal desplegable"),
        ("game library", "biblioteca de juegos"),
        ("system monitor", "monitor del sistema"),
        ("app menu (style: SUPER+SHIFT+A)", "menú de apps"),
        ("select rofi launcher", "estilo del menú de apps"),
        ("search apps, files, sums and the web", "buscar apps, archivos y web"),
        ("keybindings hint", "lista de atajos"),
        ("clipboard history", "historial del portapapeles"),
        ("clipboard manager", "gestor del portapapeles"),
        ("emoji picker", "emojis"),
        ("glyph picker", "símbolos"),
        ("file finder", "buscar archivos"),
        ("Calculator", "calculadora"),
        ("Web Search", "buscar en la web"),
        ("notification centre", "notificaciones"),
        ("toggle keyboard layout", "cambiar distribución del teclado"),
        ("game mode", "modo juego"),
        ("game launcher", "lanzador de juegos"),
        ("in-game performance overlay (MangoHud)", "rendimiento en juego (MangoHud)"),
        ("study mode (timer, no distractions)", "modo estudio"),
        ("passwords", "contraseñas"),
        ("copy the text in an area", "copiar el texto de una zona"),
        ("OCR scanner", "reconocer texto (OCR)"),
        ("screenshot an area and annotate it", "captura de una zona y anotar"),
        ("screenshot the whole screen", "captura de toda la pantalla"),
        ("partial screenshot capture", "captura parcial"),
        ("freeze and snip screen", "congelar y recortar"),
        ("print monitor", "captura del monitor"),
        ("print all monitors", "captura de todos los monitores"),
        ("start or stop screen recording", "grabar la pantalla"),
        ("screen capture] color picker", "cuentagotas"),
        ("increase volume", "subir volumen"),
        ("decrease volume", "bajar volumen"),
        ("un/mute output", "silenciar"),
        ("un/mute microphone", "silenciar micrófono"),
        ("toggle un/mute for active-window", "silenciar la ventana activa"),
        ("headphones: EQ, crossfeed, surround or plain", "auriculares: EQ, crossfeed, envolvente"),
        ("next media", "siguiente"),
        ("previous media", "anterior"),
        ("pause media", "pausa"),
        ("play media", "reproducir"),
        ("increase brightness", "subir brillo"),
        ("decrease brightness", "bajar brillo"),
        ("select a global wallpaper", "elegir fondo"),
        ("next global wallpaper", "fondo siguiente"),
        ("previous global wallpaper", "fondo anterior"),
        ("select a theme", "elegir tema"),
        ("wallbash mode selector", "modo de color"),
        ("select Hyprlock layout", "diseño de la pantalla de bloqueo"),
        ("select animations", "animaciones"),
        ("next Waybar layout", "barra: diseño siguiente"),
        ("previous Waybar layout", "barra: diseño anterior"),
        ("toggle scratchpad", "mostrar el cajón"),
        ("move focused window to scratchpad", "ventana al cajón"),
        ("move focused window silently to scratchpad", "ventana al cajón (sin ir)"),
        ("navigate to the nearest empty workspace", "escritorio vacío"),
        ("change active workspace backwards", "escritorio anterior"),
        ("change active workspace forwards", "escritorio siguiente"),
        ("move focused window to previous workspace", "ventana al escritorio anterior"),
        ("move focused window to next workspace", "ventana al escritorio siguiente"),
        ("next workspace", "escritorio siguiente"),
        ("previous workspace", "escritorio anterior"),
    ];
    if let Some((_, es)) = T.iter().find(|(en, _)| *en == d) {
        return es.to_string();
    }
    if let Some(app) = d.strip_prefix("open or focus ") {
        return format!("abrir {app}");
    }
    if let Some(dir) = d.strip_prefix("[Window Management|Move active window] ") {
        let es = match dir {
            "left" => "a la izquierda",
            "right" => "a la derecha",
            "up" => "arriba",
            "down" => "abajo",
            d => d,
        };
        return format!("mover ventana {es}");
    }
    d.to_string()
}

fn group_of(cat: &str, desc: &str) -> &'static str {
    let c = cat.to_lowercase();
    let d = desc.to_lowercase();
    if d.contains("screenshot") || d.contains("print") || d.contains("snip") || d.contains("recording") || d.contains("ocr") || d.contains("text in an area") || d.contains("color picker") {
        "Capturas"
    } else if c.starts_with("workspaces") {
        "Escritorios"
    } else if c.starts_with("window management") || c.starts_with("layout") {
        if d.contains("lock") || d.contains("logout") || d.contains("exit") {
            "Sistema"
        } else {
            "Ventanas"
        }
    } else if c.starts_with("theming") {
        "Fondos y tema"
    } else if c.contains("audio") || c.contains("media") {
        "Audio y multimedia"
    } else if c.starts_with("launcher|rofi") {
        "Menús"
    } else if c.starts_with("launcher") {
        "Apps"
    } else {
        "Sistema"
    }
}

fn read_binds(src: &str) -> Vec<Bind> {
    let mut out: Vec<Bind> = Vec::new();
    let mut seen = std::collections::HashSet::new();
    let mut ws_done = std::collections::HashSet::new();
    for line in src.lines() {
        let p: Vec<&str> = line.split('\t').collect();
        if p.len() < 3 {
            continue;
        }
        let (m, key, desc) = (p[0].parse::<u32>().unwrap_or(0), p[1], p[2].trim());
        let submap = p.get(3).copied().unwrap_or("");
        let modifier_key = ["alt_l", "alt_r", "super_l", "super_r", "control_l", "control_r", "shift_l", "shift_r"].contains(&key.to_lowercase().as_str());
        if desc.is_empty() || !submap.is_empty() || desc.starts_with("hyprshell-keybind") || modifier_key {
            continue;
        }
        let (cat, text) = match desc.strip_prefix('[').and_then(|r| r.split_once("] ")) {
            Some((c, t)) => (c, t),
            None => ("", desc),
        };
        // the numbered workspaces: one line per kind, not ten
        if cat.starts_with("Workspaces") && (key.len() == 1 && key.chars().all(|c| c.is_ascii_digit()) || key.starts_with("KP_")) {
            if key.starts_with("KP_") {
                continue;
            }
            let kind = text.trim_end_matches(|c: char| c.is_ascii_digit() || c == ' ').to_string();
            if ws_done.insert((m, kind.clone())) {
                let d = match kind.as_str() {
                    "navigate to workspace" => "ir al escritorio 1…10".into(),
                    "move focused window to workspace" => format!("{} 1…10", if cat.contains("Don't follow") { "ventana al escritorio (sin ir)" } else { "ventana al escritorio" }),
                    k => format!("{k} 1…10"),
                };
                out.push(Bind { keys: format!("{}+1…0", mods_es(m)), desc: d, group: "Escritorios" });
            }
            continue;
        }
        let keys = if m == 0 { key_es(key) } else { format!("{}+{}", mods_es(m), key_es(key)) };
        let es = desc_es(text);
        let es = if es == text { desc_es(desc) } else { es };
        let es = if es == desc { text.to_string() } else { es };
        if !seen.insert((keys.clone(), es.clone())) {
            continue;
        }
        out.push(Bind { keys, desc: es, group: group_of(cat, text) });
    }
    out
}

/// Boxes of shortcuts laid out in columns.
/// The shortcuts as a panel docked on the bottom edge: a one-line title,
/// then the groups in as few columns as fit, no boxes, every text at least
/// 4.5:1 against the panel.
const HINT_KEY: &str = "←/→ o 1-0 pestaña · ↑/↓ página · Esc cierra";
const HINT_HOLD: &str = "suelta Super para cerrar";

/// The tabs: the most used shortcuts first, then one per group.
const TABS: [&str; 10] = ["Esenciales", "Ventanas", "Mover", "Escritorios", "Apps", "Menús", "Sistema", "Audio", "Capturas", "Fondos"];

/// Window shortcuts that move, focus or resize: their own tab.
fn is_move(b: &Bind) -> bool {
    ["foco", "mover", "ensanchar", "estrechar", "acortar", "alargar", "mantener"].iter().any(|p| b.desc.starts_with(p))
}

/// What "Esenciales" shows, in this order (the first shortcut of each).
const ESSENTIAL: [&str; 16] = [
    "terminal",
    "navegador",
    "archivos",
    "buscar apps, archivos y web",
    "cerrar ventana",
    "ventana flotante",
    "pantalla completa",
    "vista de todas las ventanas",
    "ir al escritorio 1…10",
    "historial del portapapeles",
    "captura de una zona y anotar",
    "captura de toda la pantalla",
    "elegir fondo",
    "monitor del sistema (btop)",
    "bloquear",
    "menú de apagado",
];

/// The panel's logo: five rows by default, --logo-rows 7 for a larger one.
fn atajos_logo(a: &ui::Args, seed: u64) -> Text {
    let rows = a.num("logo-rows", 5i32).clamp(3, 8);
    fitting_logo(if rows <= 5 { 48 } else { 60 }, rows, a.get("logo").or(Some("delta")), seed)
}

fn tab_binds<'b>(binds: &'b [Bind], tab: usize) -> Vec<&'b Bind> {
    if tab == 0 {
        return ESSENTIAL.iter().filter_map(|d| binds.iter().find(|b| b.desc == *d)).collect();
    }
    match tab {
        1 => binds.iter().filter(|b| b.group == "Ventanas" && !is_move(b)).collect(),
        2 => binds.iter().filter(|b| b.group == "Ventanas" && is_move(b)).collect(),
        _ => {
            let g = GROUPS[(tab - 2).min(GROUPS.len() - 1)];
            binds.iter().filter(|b| b.group == g).collect()
        }
    }
}

/// Keys as keycaps: ▐SUPER▌ ▐Q▌, joined by a thin plus.
fn keycaps(keys: &str) -> Vec<String> {
    let mut parts: Vec<String> = Vec::new();
    for k in keys.split('+') {
        if k.is_empty() {
            // "Super++" style: the key is the plus itself
            if parts.last().map(|l| l.is_empty()).unwrap_or(false) {
                continue;
            }
            parts.push(String::new());
            continue;
        }
        parts.push(k.to_uppercase());
    }
    parts.into_iter().map(|p| if p.is_empty() { "+".to_string() } else { p }).collect()
}

fn keycaps_width(keys: &str) -> i32 {
    let caps = keycaps(keys);
    caps.iter().map(|c| c.chars().count() as i32 + 4).sum::<i32>() + (caps.len() as i32 - 1).max(0) * 3
}

/// The shortcuts as a panel docked on the bottom edge: a box-drawn frame
/// with the logo, tabs on the frame, keys as keycaps, two columns at most.
fn draw_atajos(f: &mut Frame, pal: &Palette, binds: &[Bind], tab: usize, page: usize, logo: &Text, hint: &str, a: f32) -> usize {
    f.fill(pal.bg);
    let (w, h) = (f.w, f.h);
    let frame_c = pal.main.lerp(pal.bg, 0.25);
    let title_c = pal.main.readable(pal.bg, 7.0);
    let desc_c = pal.text.readable(pal.bg, 9.0);
    let soft = pal.dim.lerp(pal.text, 0.5).readable(pal.bg, 4.6);
    let cap_bg = pal.bg.lerp(pal.main, 0.2);
    let cap_c = pal.text.readable(cap_bg, 8.0);
    // the frame: top and sides; the bottom stays below the screen's edge
    f.put(1, 0, '╭', frame_c, a);
    f.put(w - 2, 0, '╮', frame_c, a);
    for x in 2..w - 2 {
        f.put(x, 0, '─', frame_c, a);
    }
    for y in 1..h {
        f.put(1, y, '│', frame_c, a);
        f.put(w - 2, y, '│', frame_c, a);
    }
    // header: the logo, the title, the hint
    let lg = logo_grid(logo);
    let n = lg.len().max(1) as f32;
    for (y, r) in lg.iter().enumerate() {
        for (x, &(ch, role)) in r.iter().enumerate() {
            let c = match role {
                Role::Face => title_c.lerp(pal.second.readable(pal.bg, 6.0), y as f32 / n * 0.7),
                Role::Shade => pal.shade.lerp(title_c, 0.2),
                Role::None => continue,
            };
            f.put(4 + x as i32, 2 + y as i32, ch, c, a);
        }
    }
    let lw = lg.first().map(|r| r.len()).unwrap_or(0) as i32;
    let ty = 2 + lg.len() as i32 / 2 - 1;
    f.text(lw + 8, ty, "Atajos de teclado", title_c, a);
    f.text(lw + 8, ty + 1, hint, soft, a);
    // the tabs, set into a rule under the header
    let ry = 3 + lg.len() as i32;
    for x in 2..w - 2 {
        f.put(x, ry, '─', frame_c, a);
    }
    f.put(1, ry, '├', frame_c, a);
    f.put(w - 2, ry, '┤', frame_c, a);
    let labels: Vec<String> = TABS.iter().enumerate().map(|(i, t)| format!(" {} {} ", i + 1, t)).collect();
    let total: i32 = labels.iter().map(|l| l.chars().count() as i32 + 2).sum::<i32>() + (labels.len() as i32 - 1) * 2;
    let mut x = ((w - total) / 2).max(3);
    for (i, l) in labels.iter().enumerate() {
        let lw = l.chars().count() as i32;
        f.put(x, ry, '┤', frame_c, a);
        if i == tab {
            for k in 0..lw {
                f.tint(x + 1 + k, ry, pal.main.readable(pal.bg, 5.0), a);
            }
            f.text(x + 1, ry, l, pal.bg, a);
        } else {
            f.text(x + 1, ry, l, soft, a);
        }
        f.put(x + 1 + lw, ry, '├', frame_c, a);
        x += lw + 4;
    }
    // a soft fade on the rule at both ends
    for (k, ch) in ['▓', '▒', '░'].iter().enumerate() {
        f.put(2 + k as i32, ry, *ch, frame_c.lerp(pal.bg, 0.4), a);
        f.put(w - 3 - k as i32, ry, *ch, frame_c.lerp(pal.bg, 0.4), a);
    }
    // the shortcuts: two columns, keycaps three rows high; pages when a
    // tab holds more than fits
    let items = tab_binds(binds, tab);
    let top = ry + 2;
    let room = (h - top - 3).max(3);
    let per = (room / 3).max(1);
    let cap = (per * 2) as usize;
    let pages = items.len().div_ceil(cap).max(1);
    let page = page.min(pages - 1);
    let items: Vec<&Bind> = items.into_iter().skip(page * cap).take(cap).collect();
    let ncols = if items.len() as i32 > per { 2 } else { 1 };
    let per = if ncols == 1 { items.len() as i32 } else { (items.len() as i32 + 1) / 2 };
    let cols: Vec<&[&Bind]> = items.chunks(per.max(1) as usize).collect();
    // each column as wide as its own keys and texts; both centred together
    let widths: Vec<(i32, i32)> = cols
        .iter()
        .map(|c| (c.iter().map(|b| keycaps_width(&b.keys)).max().unwrap_or(8), c.iter().map(|b| b.desc.chars().count() as i32).max().unwrap_or(8)))
        .collect();
    let gap = 12;
    let span: i32 = widths.iter().map(|(k, d)| k + 3 + d).sum::<i32>() + gap * (widths.len() as i32 - 1);
    let mut bx = ((w - span) / 2).max(4);
    let y0 = top + ((room - per * 3) / 2).max(0);
    let edge = pal.main.readable(pal.bg, 4.5);
    let low = edge.lerp(pal.bg, 0.55);
    for (c, col) in cols.iter().enumerate() {
        let (kw, dw) = widths[c];
        for (r, b) in col.iter().enumerate() {
            let y = y0 + r as i32 * 3;
            let mut x = bx + kw - keycaps_width(&b.keys);
            for (k, label) in keycaps(&b.keys).iter().enumerate() {
                if k > 0 {
                    f.text(x, y + 1, " + ", soft, a);
                    x += 3;
                }
                let lw = label.chars().count() as i32;
                // ╭───╮ / │ Q │ / ╰───╯, the lower edge darker like a shadow
                f.put(x, y, '╭', edge, a);
                f.put(x + lw + 3, y, '╮', edge, a);
                f.put(x, y + 1, '│', edge, a);
                f.put(x + lw + 3, y + 1, '│', low, a);
                f.put(x, y + 2, '╰', low, a);
                f.put(x + lw + 3, y + 2, '╯', low, a);
                for k in 1..lw + 3 {
                    f.put(x + k, y, '─', edge, a);
                    f.put(x + k, y + 2, '─', low, a);
                }
                f.text(x + 2, y + 1, label, cap_c, a);
                x += lw + 4;
            }
            f.text(bx + kw + 3, y + 1, &b.desc, desc_c, a);
        }
        bx += kw + 3 + dw + gap;
    }
    if pages > 1 {
        let note = format!(" {} / {}  ↑↓ ", page + 1, pages);
        let nx = (w - note.chars().count() as i32) / 2;
        f.text(nx, h - 3, &note, soft, a);
    }
    let _ = cap_bg;
    pages
}

fn atajos(a: &ui::Args) {
    let src = match a.pos.get(1) {
        Some(p) => std::fs::read_to_string(p).unwrap_or_else(|e| die(&format!("{p}: {e}"))),
        None => {
            let mut s = String::new();
            let _ = std::io::Read::read_to_string(&mut std::io::stdin(), &mut s);
            s
        }
    };
    let binds = read_binds(&src);
    let pal = ui::palette(a);
    if a.has("print") {
        let (cols, rows) = (a.num("cols", 300), a.num("rows", 60));
        let mut f = Frame::new(cols, rows);
        let logo = atajos_logo(a, 1);
        draw_atajos(&mut f, &pal, &binds, a.num("tab", 0usize).min(9), a.num("page", 0usize), &logo, HINT_KEY, 1.0);
        for y in 0..f.h {
            let line: String = (0..f.w).map(|x| f.ch[(y * f.w + x) as usize]).collect();
            println!("{}", line.trim_end());
        }
        eprintln!("{} shortcuts", binds.len());
        return;
    }
    // the shortcuts came on stdin: keys come from the terminal itself
    if a.pos.get(1).is_none() {
        if let Ok(tty) = std::fs::OpenOptions::new().read(true).open("/dev/tty") {
            use std::os::fd::AsRawFd;
            unsafe { libc::dup2(tty.as_raw_fd(), libc::STDIN_FILENO) };
        }
    }
    // the panel with motion (atajos5.rs); the drawing above is its base
    if !a.has("still") {
        atajos5::run(a, binds, pal);
        return;
    }
    term::catch_signals();
    let hold = a.has("hold");
    let until = a.get("until-file").map(String::from);
    let t = term::Term::open();
    let (cols, rows) = term::size().unwrap_or((200, 40));
    let hint = if hold { HINT_HOLD } else { HINT_KEY };
    let logo = atajos_logo(a, ui::now_seed());
    let (mut tab, mut page) = (0usize, 0usize);
    let mut f = Frame::new(cols, rows);
    let mut buf = Vec::new();
    // the panel's colour is the terminal's own background, so kitty's
    // see-through glass (and the blur behind it) shows
    let _ = write!(std::io::stdout(), "\x1b]11;#{:02x}{:02x}{:02x}\x07", pal.bg.0, pal.bg.1, pal.bg.2);
    let start = Instant::now();
    loop {
        if term::QUIT.load(std::sync::atomic::Ordering::SeqCst) {
            break;
        }
        let now = start.elapsed().as_secs_f32();
        if hold && (until.as_ref().is_some_and(|f| std::path::Path::new(f).exists()) || now > 60.0) {
            break;
        }
        if let Some((c, r)) = term::size() {
            if (c, r) != (f.w, f.h) {
                f = Frame::new(c, r);
            }
        }
        let pages = draw_atajos(&mut f, &pal, &binds, tab, page, &logo, hint, ease_out(now / 0.15));
        page = page.min(pages - 1);
        write_clear(&f, pal.bg, &mut buf);
        t.write(&buf);
        match ui::read_events(if now < 0.2 { 16 } else if hold { 50 } else { 500 }) {
            None => break,
            Some(evs) => {
                let mut close = false;
                for e in evs {
                    match e {
                        Ev::Left | Ev::BackTab => (tab, page) = ((tab + TABS.len() - 1) % TABS.len(), 0),
                        Ev::Right | Ev::Tab => (tab, page) = ((tab + 1) % TABS.len(), 0),
                        Ev::Up => page = page.saturating_sub(1),
                        Ev::Down => page = (page + 1).min(pages - 1),
                        Ev::Char(c) if ('1'..='9').contains(&c) => (tab, page) = ((c as usize - '1' as usize).min(TABS.len() - 1), 0),
                        Ev::Char('0') => (tab, page) = (9, 0),
                        Ev::Hover(..) | Ev::Other | Ev::FocusOut | Ev::Click(..) => {}
                        _ => close = true,
                    }
                }
                if close && !hold && now > 0.15 {
                    break;
                }
            }
        }
    }
}

/// The panel as it comes up from the bottom edge, stays, and goes back
/// down: the compositor's slide, glass with blur, rounded top corners.
fn record_atajos(a: &ui::Args) {
    let out = a.pos.get(1).cloned().unwrap_or_else(|| die("record-atajos OUT FILE"));
    let src = std::fs::read_to_string(a.pos.get(2).unwrap_or_else(|| die("record-atajos OUT FILE"))).unwrap_or_else(|e| die(&e.to_string()));
    let binds = read_binds(&src);
    let pal = ui::palette(a);
    let screen = a.wh("screen").unwrap_or((3440, 1440));
    let px = a.num("font-px", 16.0f32);
    let mut rec = ui::Recorder::new(&out, screen, px, 30.0, a.wh("size")).unwrap_or_else(|e| die(&e));
    let (sw, sh) = (rec.r.width(), rec.r.height());
    // the panel window, as the rule places it
    let (cw, chh) = (rec.r.cw, rec.r.chh);
    let (pw, ph) = ((sw as f32 * a.num("width", 0.66f32)) as usize, (sh as f32 * a.num("height", 0.6f32)) as usize);
    let (pcols, prows) = ((pw - 2 * 12) / cw, (ph - 12) / chh);
    let font = std::env::var("FORGE_SCREENSAVER_FONT").unwrap_or_else(|_| ui::DEFAULT_FONT.into());
    let mut pr = raster::Raster::new(&font, px, pcols, prows).unwrap_or_else(|e| die(&e));
    let logo = atajos_logo(a, a.num("seed", 3u64));
    let mut f = Frame::new(pcols as i32, prows as i32);
    let mut cv = Canvas::new(pcols as i32, prows as i32, Rgb(0, 0, 0));
    // the tabs shown, one after another: (tab, seconds)
    let parse = |t: &str| -> Option<(usize, usize)> {
        let mut it = t.split('.');
        Some((it.next()?.parse::<usize>().ok()?.min(9), it.next().and_then(|p| p.parse().ok()).unwrap_or(0)))
    };
    let shown: Vec<((usize, usize), f32)> = match a.get("tabs") {
        Some(l) => l.split(',').filter_map(parse).map(|t| (t, 1.3)).collect(),
        None => vec![((0, 0), 2.2), ((1, 0), 1.3), ((2, 0), 1.3), ((4, 0), 1.3), ((4, 1), 1.3), ((8, 0), 1.3)],
    };
    let v5 = !a.has("still");
    let mut pics: Vec<Vec<u8>> = Vec::new();
    if !v5 {
        for &((tab, page), _) in &shown {
            draw_atajos(&mut f, &pal, &binds, tab, page, &logo, HINT_KEY, 1.0);
            f.to_canvas(&mut cv);
            pr.draw(&cv);
            pics.push(pr.fb.clone());
        }
    }
    let pic_at = |t: f32| -> usize {
        let mut acc = 0.5 + 0.38;
        for (i, &(_, d)) in shown.iter().enumerate() {
            acc += d;
            if t < acc {
                return i;
            }
        }
        shown.len() - 1
    };
    let (tw, th) = (pr.width(), pr.height());
    let wall = ui::wallpaper_pixels(sw, sh, false).unwrap_or_else(|| vec![pal.bg; sw * sh]);
    // the blur behind the glass: a small copy, read back smoothly
    let (bw, bh) = (sw / 24, sh / 24);
    let small = ui::wallpaper_pixels(bw, bh, false).unwrap_or_else(|| vec![pal.bg; bw * bh]);
    let blur = |x: usize, y: usize| -> Rgb {
        let fx = (x as f32 / sw as f32 * bw as f32 - 0.5).clamp(0.0, bw as f32 - 1.001);
        let fy = (y as f32 / sh as f32 * bh as f32 - 0.5).clamp(0.0, bh as f32 - 1.001);
        let (x0, y0) = (fx as usize, fy as usize);
        let (dx, dy) = (fx - x0 as f32, fy - y0 as f32);
        let p = |x, y| small[y * bw + x];
        p(x0, y0).lerp(p(x0 + 1, y0), dx).lerp(p(x0, y0 + 1).lerp(p(x0 + 1, y0 + 1), dx), dy)
    };
    let radius = 16.0f32;
    let sink = 18usize; // below the edge: the bottom corners stay hidden
    let px0 = (sw - pw) / 2;
    let (up, stay, down) = (0.38f32, if v5 { atajos5::DEMO_SECONDS } else { shown.iter().map(|s| s.1).sum::<f32>() }, 0.3f32);
    let total = 0.5 + up + stay + down + 0.5;
    let png = out.ends_with(".png");
    let mut fb = vec![0u8; sw * sh * 3];
    let mut t = if png { 0.5 + up + 0.1 } else { 0.0 };
    while t < total {
        // how far up: ease-out coming, ease-in going
        let k = if t < 0.5 {
            0.0
        } else if t < 0.5 + up {
            let u = (t - 0.5) / up;
            if v5 {
                // ease out with a slight overshoot
                let (c1, c3) = (0.35f32, 1.35f32);
                1.0 + c3 * (u - 1.0).powi(3) + c1 * (u - 1.0).powi(2)
            } else {
                1.0 - (1.0 - u).powi(3)
            }
        } else if t < 0.5 + up + stay {
            1.0
        } else {
            let u = ((t - 0.5 - up - stay) / down).min(1.0);
            1.0 - u * u
        };
        let top = sh as f32 - (ph - sink) as f32 * k;
        let owned;
        let pfb: &Vec<u8> = if v5 {
            let pt = a.num("demo-at", (t - 0.5).max(0.0));
            let st = atajos5::scripted(&binds, pt);
            atajos5::draw(&mut f, &pal, &binds, &st, &logo, atajos5::HINT, pt);
            f.to_canvas(&mut cv);
            pr.draw(&cv);
            owned = pr.fb.clone();
            &owned
        } else {
            &pics[pic_at(t)]
        };
        let py0 = top.round() as i64;
        for y in 0..sh {
            for x in 0..sw {
                let w = wall[y * sw + x];
                let mut c = w;
                let ly = y as i64 - py0;
                let lx = x as i64 - px0 as i64;
                if k > 0.0 && ly >= 0 && (ly as usize) < ph && lx >= 0 && (lx as usize) < pw {
                    // rounded top corners, 1 px soft
                    let (fx, fy) = (lx as f32 + 0.5, ly as f32 + 0.5);
                    let cx = if fx < radius { radius - fx } else if fx > pw as f32 - radius { fx - (pw as f32 - radius) } else { 0.0 };
                    let cy = if fy < radius { radius - fy } else { 0.0 };
                    let d = (cx * cx + cy * cy).sqrt() - radius;
                    let cover = (0.5 - d).clamp(0.0, 1.0);
                    if cover > 0.0 {
                        let glass = blur(x, y).lerp(pal.bg, 0.84);
                        let mut p = glass;
                        // the text, added over the glass
                        let (tx, ty) = (lx as usize).checked_sub(12).zip((ly as usize).checked_sub(8)).unwrap_or((usize::MAX, 0));
                        if tx < tw && ty < th {
                            let o = (ty * tw + tx) * 3;
                            let add = |g: u8, t: u8, b: u8| (g as i32 + t as i32 - b as i32).clamp(0, 255) as u8;
                            p = Rgb(add(p.0, pfb[o], pal.bg.0), add(p.1, pfb[o + 1], pal.bg.1), add(p.2, pfb[o + 2], pal.bg.2));
                        }
                        c = w.lerp(p, cover);
                    }
                } else if k > 0.0 && ly < 0 && ly > -28 && lx > -20 && (lx as usize) < pw + 20 {
                    // a soft shadow above it
                    let s = (1.0 + ly as f32 / 28.0).powi(2) * 0.35 * k;
                    c = w.lerp(Rgb(0, 0, 0), s);
                }
                let o = (y * sw + x) * 3;
                fb[o] = c.0;
                fb[o + 1] = c.1;
                fb[o + 2] = c.2;
            }
        }
        if !rec.raw(&fb) || png {
            break;
        }
        t += 1.0 / 30.0;
    }
    if !rec.finish() {
        die("ffmpeg failed");
    }
    println!("{out}: panel {pcols}x{prows} cells, {} shortcuts", binds.len());
}

// ---------------------------------------------------------------------------
// the screenshot flash and thumbnail

const SHADES: [char; 4] = ['░', '▒', '▓', '█'];

/// A diagonal band of blocks sweeping across, at time t (0..1).
fn draw_flash(f: &mut Frame, pal: &Palette, t: f32, clear: Rgb) {
    f.fill(clear);
    let (w, h) = (f.w as f32, f.h as f32);
    let band = 0.16;
    let pos = -band + t * (1.0 + 2.0 * band);
    for y in 0..f.h {
        for x in 0..f.w {
            let u = (x as f32 / w.max(1.0) * 0.75 + y as f32 / h.max(1.0) * 0.25) + (hf(x, y, 3) - 0.5) * 0.05;
            let d = (u - pos).abs() / band;
            if d >= 1.0 {
                continue;
            }
            let k = 1.0 - d;
            let ch = SHADES[((k * 3.99) as usize).min(3)];
            let c = pal.main.lerp(Rgb(255, 255, 255), 0.35 * k).lerp(pal.second, 0.3 * (1.0 - k));
            f.put(x, y, ch, c, 1.0);
        }
    }
    // a thin frame round the captured area while it passes
    let fa = 1.0 - smooth(0.6, 1.0, t);
    f.boxed(0, 0, f.w, f.h, pal.main, fa, false);
}

/// The area (pixels, from the window's corner) in cells: x, y, w, h.
fn area_cells(a: &ui::Args, cols: i32, rows: i32) -> (i32, i32, i32, i32) {
    let full = (0, 0, cols, rows);
    let Some(v) = a.get("area") else { return full };
    let p: Vec<f32> = v.split(|c| c == ',' || c == ' ' || c == 'x').filter_map(|x| x.parse().ok()).collect();
    if p.len() != 4 {
        return full;
    }
    let mut ws: libc::winsize = unsafe { std::mem::zeroed() };
    unsafe { libc::ioctl(libc::STDOUT_FILENO, libc::TIOCGWINSZ, &mut ws) };
    if ws.ws_xpixel == 0 || ws.ws_ypixel == 0 {
        return full;
    }
    let (cw, chh) = (ws.ws_xpixel as f32 / cols as f32, ws.ws_ypixel as f32 / rows as f32);
    let x0 = ((p[0] / cw).floor() as i32).clamp(0, cols - 1);
    let y0 = ((p[1] / chh).floor() as i32).clamp(0, rows - 1);
    let x1 = (((p[0] + p[2]) / cw).ceil() as i32).clamp(x0 + 1, cols);
    let y1 = (((p[1] + p[3]) / chh).ceil() as i32).clamp(y0 + 1, rows);
    (x0, y0, x1 - x0, y1 - y0)
}

fn flash(a: &ui::Args) {
    term::catch_signals();
    let pal = ui::palette(a);
    let secs: f32 = a.num("seconds", 0.32f32);
    let t = term::Term::open();
    let (cols, rows) = term::size().unwrap_or((80, 24));
    let (ax, ay, aw, ah) = area_cells(a, cols, rows);
    let mut f = Frame::new(cols, rows);
    let mut sub = Frame::new(aw, ah);
    let mut buf = Vec::new();
    let start = Instant::now();
    // a fixed colour that never shows: those cells stay see-through
    let clear = Rgb(1, 2, 3);
    loop {
        let now = start.elapsed().as_secs_f32();
        if now > secs || term::QUIT.load(std::sync::atomic::Ordering::SeqCst) {
            break;
        }
        draw_flash(&mut sub, &pal, now / secs, clear);
        f.fill(clear);
        for y in 0..ah {
            for x in 0..aw {
                let (i, j) = ((y * aw + x) as usize, ((ay + y) * cols + ax + x) as usize);
                f.ch[j] = sub.ch[i];
                f.fg[j] = sub.fg[i];
            }
        }
        write_clear(&f, clear, &mut buf);
        t.write(&buf);
        std::thread::sleep(std::time::Duration::from_millis(16));
    }
}

fn thumb(a: &ui::Args) {
    let (inp, out) = match (a.pos.get(1), a.pos.get(2)) {
        (Some(i), Some(o)) => (i.clone(), o.clone()),
        _ => die("thumb IN OUT.png"),
    };
    let pal = ui::palette(a);
    let font = std::env::var("FORGE_SCREENSAVER_FONT").unwrap_or_else(|_| ui::DEFAULT_FONT.into());
    let px: f32 = a.num("font-px", 12.0f32);
    // the picture's size, to keep its shape (a half block is about square)
    let id = std::process::Command::new("magick").args(["identify", "-format", "%w %h", &format!("{inp}[0]")]).output().unwrap_or_else(|e| die(&format!("magick: {e}")));
    let s = String::from_utf8_lossy(&id.stdout);
    let mut it = s.split_whitespace().map(|x| x.parse::<f32>().unwrap_or(1.0));
    let (iw, ih) = (it.next().unwrap_or(16.0).max(1.0), it.next().unwrap_or(9.0).max(1.0));
    let maxc: f32 = a.num("cols", 64.0f32);
    let maxr: f32 = a.num("rows", 22.0f32);
    let k = (maxc / iw).min(maxr * 2.0 / ih);
    let (pw, ph) = (((iw * k).round() as usize).max(2), (((ih * k) / 2.0).round() as usize * 2).max(2));
    let raw = std::process::Command::new("magick")
        .arg(format!("{inp}[0]"))
        .args(["-resize", &format!("{pw}x{ph}!"), "-depth", "8", "rgb:-"])
        .output()
        .unwrap_or_else(|e| die(&format!("magick: {e}")));
    if raw.stdout.len() != pw * ph * 3 {
        die("could not read the picture");
    }
    let img: Vec<Rgb> = raw.stdout.chunks_exact(3).map(|p| Rgb(p[0], p[1], p[2])).collect();
    let (cols, rows) = (pw as i32 + 2, (ph / 2) as i32 + 2);
    let mut f = Frame::new(cols, rows);
    f.fill(pal.bg);
    for y in 0..ph as i32 {
        for x in 0..pw as i32 {
            f.px(x + 1, y + 2, img[y as usize * pw + x as usize], 1.0);
        }
    }
    f.boxed(0, 0, cols, rows, pal.main, 1.0, false);
    f.text(2, 0, " captura ", pal.main, 1.0);
    let mut r = raster::Raster::new(&font, px, cols as usize, rows as usize).unwrap_or_else(|e| die(&e));
    let mut cv = Canvas::new(cols, rows, pal.bg);
    f.to_canvas(&mut cv);
    r.draw(&cv);
    let mut m = std::process::Command::new("magick")
        .args(["-size", &format!("{}x{}", r.width(), r.height()), "-depth", "8", "rgb:-", &format!("png:{out}")])
        .stdin(std::process::Stdio::piped())
        .spawn()
        .unwrap_or_else(|e| die(&format!("magick: {e}")));
    let _ = m.stdin.take().unwrap().write_all(&r.fb);
    if !m.wait().map(|s| s.success()).unwrap_or(false) {
        die("could not write the thumbnail");
    }
}

fn record_flash(a: &ui::Args) {
    // a preview of the flash over a still: OUT.mp4 IN.png
    let (out, inp) = match (a.pos.get(1), a.pos.get(2)) {
        (Some(o), Some(i)) => (o.clone(), i.clone()),
        _ => die("record-flash OUT.mp4 IN.png"),
    };
    let pal = ui::palette(a);
    let screen = a.wh("screen").unwrap_or((1200, 700));
    let fps = 30.0;
    let mut rec = ui::Recorder::new(&out, screen, a.num("font-px", 16.0f32), fps, a.wh("size")).unwrap_or_else(|e| die(&e));
    let (cols, rows) = (rec.cols, rec.rows);
    std::env::set_var("FORGE_ASCII_WALLPAPER", &inp);
    let img = ui::wallpaper_pixels(cols as usize, rows as usize * 2, false).unwrap_or_default();
    let secs = a.num("seconds", 0.32f32);
    let clear = Rgb(1, 2, 3);
    let mut fl = Frame::new(cols, rows);
    let mut f = Frame::new(cols, rows);
    let n = (fps * (secs + 0.6)) as i32;
    for i in 0..n {
        let t = i as f32 / fps - 0.3;
        f.backdrop(&img, pal.bg, 0.0, pal.bg);
        if (0.0..=secs).contains(&t) {
            draw_flash(&mut fl, &pal, t / secs, clear);
            for k in 0..fl.ch.len() {
                if fl.ch[k] != ' ' {
                    f.ch[k] = fl.ch[k];
                    f.fg[k] = fl.fg[k];
                }
            }
        }
        rec.frame(&f);
    }
    if !rec.finish() {
        die("ffmpeg failed");
    }
}

/// Just enough of a terminal to replay what btop writes: cursor moves,
/// erasing and true colours. None is the terminal's default colour.
struct Vt {
    w: i32,
    h: i32,
    cells: Vec<(char, Option<Rgb>, Option<Rgb>)>,
}

impl Vt {
    fn run(w: i32, h: i32, data: &[u8]) -> Vt {
        let mut vt = Vt { w, h, cells: vec![(' ', None, None); (w * h) as usize] };
        let (mut x, mut y) = (0i32, 0i32);
        let (mut fg, mut bg): (Option<Rgb>, Option<Rgb>) = (None, None);
        let mut saved = (0, 0);
        let s = String::from_utf8_lossy(data);
        let c: Vec<char> = s.chars().collect();
        let mut i = 0;
        let ansi = |n: i64| -> Rgb {
            const B: [Rgb; 16] = [
                Rgb(0, 0, 0), Rgb(205, 0, 0), Rgb(0, 205, 0), Rgb(205, 205, 0), Rgb(0, 0, 238), Rgb(205, 0, 205), Rgb(0, 205, 205), Rgb(229, 229, 229),
                Rgb(127, 127, 127), Rgb(255, 0, 0), Rgb(0, 255, 0), Rgb(255, 255, 0), Rgb(92, 92, 255), Rgb(255, 0, 255), Rgb(0, 255, 255), Rgb(255, 255, 255),
            ];
            match n {
                0..=15 => B[n as usize],
                16..=231 => {
                    let n = n - 16;
                    let v = |k: i64| if k == 0 { 0 } else { (55 + k * 40) as u8 };
                    Rgb(v(n / 36), v((n / 6) % 6), v(n % 6))
                }
                _ => {
                    let g = (8 + (n - 232) * 10).clamp(0, 255) as u8;
                    Rgb(g, g, g)
                }
            }
        };
        while i < c.len() {
            let ch = c[i];
            match ch {
                '\x1b' => {
                    let n = c.get(i + 1).copied().unwrap_or(' ');
                    if n == '[' {
                        let mut j = i + 2;
                        while j < c.len() && !('@'..='~').contains(&c[j]) {
                            j += 1;
                        }
                        let ps: String = c[i + 2..j.min(c.len())].iter().collect();
                        let priv_ = ps.starts_with('?');
                        let p: Vec<i64> = ps.trim_start_matches('?').split(';').map(|v| v.parse().unwrap_or(0)).collect();
                        let p1 = |k: usize, d: i64| p.get(k).copied().filter(|&v| v != 0).unwrap_or(d);
                        match c.get(j).copied().unwrap_or(' ') {
                            'H' | 'f' => {
                                y = p1(0, 1) as i32 - 1;
                                x = p1(1, 1) as i32 - 1;
                            }
                            'A' => y -= p1(0, 1) as i32,
                            'B' => y += p1(0, 1) as i32,
                            'C' => x += p1(0, 1) as i32,
                            'D' => x -= p1(0, 1) as i32,
                            'G' => x = p1(0, 1) as i32 - 1,
                            'd' => y = p1(0, 1) as i32 - 1,
                            'J' if !priv_ => {
                                if p.first().copied().unwrap_or(0) == 2 {
                                    vt.cells.fill((' ', None, bg));
                                }
                            }
                            'K' => {
                                for k in x.max(0)..w {
                                    if let Some(cl) = vt.at(k, y) {
                                        *cl = (' ', None, bg);
                                    }
                                }
                            }
                            'm' => {
                                let mut k = 0;
                                while k < p.len() {
                                    match p[k] {
                                        0 => (fg, bg) = (None, None),
                                        38 | 48 if p.get(k + 1) == Some(&2) && k + 4 < p.len() => {
                                            let col = Rgb(p[k + 2] as u8, p[k + 3] as u8, p[k + 4] as u8);
                                            if p[k] == 38 { fg = Some(col) } else { bg = Some(col) }
                                            k += 4;
                                        }
                                        38 | 48 if p.get(k + 1) == Some(&5) && k + 2 < p.len() => {
                                            let col = ansi(p[k + 2]);
                                            if p[k] == 38 { fg = Some(col) } else { bg = Some(col) }
                                            k += 2;
                                        }
                                        39 => fg = None,
                                        49 => bg = None,
                                        v @ 30..=37 => fg = Some(ansi(v - 30)),
                                        v @ 90..=97 => fg = Some(ansi(v - 90 + 8)),
                                        v @ 40..=47 => bg = Some(ansi(v - 40)),
                                        _ => {}
                                    }
                                    k += 1;
                                }
                            }
                            _ => {}
                        }
                        i = j + 1;
                        continue;
                    } else if n == ']' || n == 'P' || n == '_' {
                        // a string up to BEL or ESC \\
                        let mut j = i + 2;
                        while j < c.len() && c[j] != '\x07' && !(c[j] == '\x1b' && c.get(j + 1) == Some(&'\\')) {
                            j += 1;
                        }
                        i = j + if c.get(j) == Some(&'\x07') { 1 } else { 2 };
                        continue;
                    } else if n == '(' || n == ')' {
                        // character set choice: ESC ( B
                        i += 3;
                        continue;
                    } else if n == '7' {
                        saved = (x, y);
                    } else if n == '8' {
                        (x, y) = saved;
                    }
                    i += 2;
                    continue;
                }
                '\r' => x = 0,
                '\n' => y += 1,
                '\x08' => x -= 1,
                c0 if (c0 as u32) < 0x20 => {}
                _ => {
                    if let Some(cl) = vt.at(x, y) {
                        *cl = (ch, fg, bg);
                    }
                    x += 1;
                }
            }
            i += 1;
        }
        vt
    }
    fn at(&mut self, x: i32, y: i32) -> Option<&mut (char, Option<Rgb>, Option<Rgb>)> {
        (x >= 0 && y >= 0 && x < self.w && y < self.h).then(|| &mut self.cells[(y * self.w + x) as usize])
    }
}

fn record_sysmon(a: &ui::Args) {
    let (out, inp) = match (a.pos.get(1), a.pos.get(2)) {
        (Some(o), Some(i)) => (o.clone(), i.clone()),
        _ => die("record-sysmon OUT.png BTOP.ansi --cols C --rows R"),
    };
    let (cols, rows, head): (i32, i32, i32) = (a.num("cols", 200), a.num("rows", 50), a.num("head", 5));
    let data = std::fs::read(&inp).unwrap_or_else(|e| die(&e.to_string()));
    let vt = Vt::run(cols, rows - head - 1, &data);
    let pal = ui::palette(a);
    let font = std::env::var("FORGE_SCREENSAVER_FONT").unwrap_or_else(|_| ui::DEFAULT_FONT.into());
    let px: f32 = a.num("font-px", 16.0f32);
    let (cw, chh) = raster::Raster::cell_size(&font, px).unwrap_or((9, 20));
    // the window over the blurred wallpaper, the terminal's glass (0.72)
    let wall = ui::wallpaper_pixels(cols as usize, rows as usize * 2, false).unwrap_or_default();
    let mut f = Frame::new(cols, rows);
    let glass = pal.bg;
    f.backdrop(&wall, glass, a.num("glass", 0.9f32), glass);
    let mut hf_ = Frame::new(cols, head);
    let logo = fitting_logo((cols / 3).clamp(10, 72), (head - 3).clamp(1, 7), a.get("logo").or(Some("delta")), a.num("seed", 4u64));
    draw_header(&mut hf_, &pal, &logo, 1.0);
    for y in 0..head {
        for x in 0..cols {
            let i = (y * cols + x) as usize;
            f.ch[i] = hf_.ch[i];
            f.fg[i] = hf_.fg[i];
        }
    }
    for x in 0..cols {
        f.put(x, head, '─', pal.dim.lerp(pal.bg, 0.3), 1.0);
    }
    for y in 0..vt.h {
        for x in 0..cols {
            let (ch, fg, bg) = vt.cells[(y * cols + x) as usize];
            let fy = y + head + 1;
            if let Some(b) = bg {
                f.tint(x, fy, b, 1.0);
            }
            if ch != ' ' {
                f.put(x, fy, ch, fg.unwrap_or(pal.text), 1.0);
            }
        }
    }
    let mut r = raster::Raster::new(&font, px, cols as usize, rows as usize).unwrap_or_else(|e| die(&e));
    let mut cv = Canvas::new(cols, rows, pal.bg);
    f.to_canvas(&mut cv);
    r.draw(&cv);
    let _ = (cw, chh);
    let mut m = std::process::Command::new("magick")
        .args(["-size", &format!("{}x{}", r.width(), r.height()), "-depth", "8", "rgb:-", &format!("png:{out}")])
        .stdin(std::process::Stdio::piped())
        .spawn()
        .unwrap_or_else(|e| die(&format!("magick: {e}")));
    let _ = m.stdin.take().unwrap().write_all(&r.fb);
    let _ = m.wait();
}

fn main() {
    let a = ui::Args::parse(&["json", "no-palette", "print", "hold", "help", "still"]);
    if a.has("help") {
        println!("{}", include_str!("main.rs").lines().take_while(|l| l.starts_with("//!")).map(|l| l.trim_start_matches("//!").strip_prefix(' ').unwrap_or("")).collect::<Vec<_>>().join("\n"));
        return;
    }
    match a.pos.first().map(|s| s.as_str()) {
        Some("logo") => logo(&a),
        Some("header") => header(&a),
        Some("atajos") => atajos(&a),
        Some("record-atajos") => record_atajos(&a),
        Some("flash") => flash(&a),
        Some("record-flash") => record_flash(&a),
        Some("thumb") => thumb(&a),
        Some("record-sysmon") => record_sysmon(&a),
        _ => die("logo | header | atajos | flash | thumb (see --help)"),
    }
}
