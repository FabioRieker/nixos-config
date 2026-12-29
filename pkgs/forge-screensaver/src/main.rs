//! forge-screensaver-run: an animated text-mode screensaver. The logo and
//! the time take turns, each told by one of thirteen scenes at random.
//!
//!   forge-screensaver-run [--effect NAME] [--logo NAME[,NAME...]|aleatorio]
//!                         [--fps N] [--clock | --logo-only] [--seed N]
//!                         [--pidfile FILE]
//!       run in this terminal; any key, mouse movement or losing focus ends it
//!   forge-screensaver-run list     the effects
//!   forge-screensaver-run logos    the logos (default "elegidos": the eleven
//!                                  drawn ones in turn; aleatorio: all)
//!   forge-screensaver-run record OUT.mp4|OUT.png [--effect NAME]
//!       [--cols C --rows R | --screen WxH] [--seconds S] [--fps F]
//!       [--speed X] [--size WxH] [--at T] [--font FILE] [--font-px PX]
//!       [--clock-start HH:MM:SS] [--logo STYLE] [--clock]
//!       draw frames without any window and encode them with ffmpeg
//!   forge-screensaver-run frames [--effect NAME] [--cols C --rows R]
//!       [--seconds S] [--fps F] [--clock]
//!       print the terminal output of S seconds to stdout (tests)
//!   record and frames also take --lettering none|logo|clock (with
//!   --effect): that one scene with fixed times, --enter S --hold S --exit S
//!   (the login intro, the wallpapers)

mod art;
mod picked;
mod canvas;
mod font;
mod fx;
mod palette;
mod raster;
mod show;
mod term;
mod util;

use canvas::Canvas;
use show::{Opts, Show};
use std::io::Write;
use std::time::Instant;

struct Args {
    cmd: String,
    out: Option<String>,
    kv: std::collections::HashMap<String, String>,
    flags: std::collections::HashSet<String>,
}

fn parse() -> Args {
    let mut it = std::env::args().skip(1).peekable();
    let mut a = Args { cmd: "run".into(), out: None, kv: Default::default(), flags: Default::default() };
    let flags = ["--clock", "--logo-only", "--no-palette", "--help", "-h"];
    while let Some(x) = it.next() {
        if flags.contains(&x.as_str()) {
            a.flags.insert(x);
        } else if let Some(k) = x.strip_prefix("--") {
            if let Some((k, v)) = k.split_once('=') {
                a.kv.insert(k.into(), v.into());
            } else {
                a.kv.insert(k.into(), it.next().unwrap_or_default());
            }
        } else if a.cmd == "run" && ["list", "logos", "record", "frames", "run"].contains(&x.as_str()) {
            a.cmd = x;
        } else {
            a.out = Some(x);
        }
    }
    a
}

fn die(msg: &str) -> ! {
    eprintln!("forge-screensaver-run: {msg}");
    std::process::exit(2)
}

impl Args {
    fn num<T: std::str::FromStr>(&self, k: &str, d: T) -> T {
        match self.kv.get(k) {
            Some(v) => v.parse().unwrap_or_else(|_| die(&format!("--{k}: not a number: {v}"))),
            None => d,
        }
    }
    fn wh(&self, k: &str) -> Option<(usize, usize)> {
        let v = self.kv.get(k)?;
        let (w, h) = v.split_once('x')?;
        Some((w.parse().ok()?, h.parse().ok()?))
    }
    fn opts(&self) -> Opts {
        // one logo, several separated by commas, or "aleatorio" for all
        let styles: Vec<font::Style> = match self.kv.get("logo").map(|s| s.as_str()) {
            None | Some("elegidos") => font::PICKED.to_vec(),
            Some("aleatorio") | Some("random") => font::STYLES.iter().map(|s| s.1).collect(),
            Some(s) => s
                .split(',')
                .filter(|x| !x.is_empty())
                .map(|x| font::Style::parse(x).unwrap_or_else(|| die(&format!("unknown logo: {x} (see: forge-screensaver-run logos)"))))
                .collect(),
        };
        let styles = if styles.is_empty() { vec![font::Style::Bloque] } else { styles };
        let style = styles[0];
        let only = self.kv.get("effect").filter(|e| e.as_str() != "random").cloned();
        if let Some(e) = &only {
            if !fx::LIST.iter().any(|(n, _)| n == e) {
                die(&format!("unknown effect: {e} (see: forge-screensaver-run list)"));
            }
        }
        let kind = if self.flags.contains("--clock") {
            Some(true)
        } else if self.flags.contains("--logo-only") {
            Some(false)
        } else {
            None
        };
        let seed = self.num("seed", show::epoch() as u64 ^ std::process::id() as u64);
        let clock_base = self.kv.get("clock-start").map(|s| {
            let p: Vec<f64> = s.split(':').map(|x| x.parse().unwrap_or(0.0)).collect();
            let secs = p.first().unwrap_or(&0.0) * 3600.0 + p.get(1).unwrap_or(&0.0) * 60.0 + p.get(2).unwrap_or(&0.0);
            // today at that local time
            let now = show::epoch();
            let n = show::local_time(now);
            let today = now - (n.hh as f64 * 3600.0 + n.mm as f64 * 60.0 + (now % 60.0).floor());
            today + secs
        });
        let palette = if self.flags.contains("--no-palette") { palette::Palette::fallback() } else { palette::Palette::load() };
        Opts { style, styles, only, kind, seed, clock_base, palette }
    }
}

fn main() {
    let a = parse();
    if a.flags.contains("--help") || a.flags.contains("-h") {
        println!("{}", include_str!("main.rs").lines().take_while(|l| l.starts_with("//!")).map(|l| l.trim_start_matches("//!").strip_prefix(' ').unwrap_or("")).collect::<Vec<_>>().join("\n"));
        return;
    }
    match a.cmd.as_str() {
        "list" => {
            for (n, d) in fx::LIST {
                println!("{n:<13} {d}");
            }
        }
        "logos" => {
            for (n, _, d) in font::STYLES {
                println!("{n:<13} {d}");
            }
        }
        "record" => record(&a),
        "frames" => frames(&a),
        _ => run(&a),
    }
}

/// Is the window that has focus now another screensaver window?
fn focus_is_ours() -> bool {
    std::process::Command::new("hyprctl")
        .args(["activewindow", "-j"])
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).contains("screensaver"))
        .unwrap_or(false)
}

fn run(a: &Args) {
    let fps: f32 = a.num("fps", 60.0f32).clamp(5.0, 240.0);
    term::catch_signals();
    let (mut cols, mut rows) = term::size().unwrap_or((120, 40));
    let opts = a.opts();
    let pidfile = a.kv.get("pidfile").cloned();
    if let Some(p) = &pidfile {
        let _ = std::fs::write(p, format!("{}\n", std::process::id()));
    }
    let t = term::Term::open();
    let start = Instant::now();
    let mut show = Show::new(cols, rows, opts, 0.0);
    let mut cv = Canvas::new(cols, rows, util::Rgb(0, 0, 0));
    let mut diff = term::Diff::new();
    let frame = 1.0 / fps;
    let mut last = 0.0f32;
    let mut next = 0.0f32;
    loop {
        if term::QUIT.load(std::sync::atomic::Ordering::SeqCst) {
            break;
        }
        let now = start.elapsed().as_secs_f32();
        if let Some((c, r)) = term::size() {
            if (c, r) != (cols, rows) {
                (cols, rows) = (c, r);
                cv = Canvas::new(cols, rows, cv.bg);
                show.resize(cols, rows, now);
            }
        }
        let dt = (now - last).clamp(0.0, 0.1);
        last = now;
        show.frame(now, dt, &mut cv);
        t.write(diff.frame(&cv));
        next += frame;
        if next < now {
            next = now; // fell behind: do not try to catch up
        }
        let wait = ((next - start.elapsed().as_secs_f32()) * 1000.0) as i32;
        // the first moments: ignore what was already typed or moving
        if now < 0.7 {
            std::thread::sleep(std::time::Duration::from_millis(wait.max(0) as u64));
            t.drain();
            continue;
        }
        match t.wait(wait) {
            term::Input::Quit => break,
            term::Input::FocusOut => {
                if !focus_is_ours() {
                    break;
                }
            }
            term::Input::Nothing => {}
        }
    }
    drop(t);
    if let Some(p) = &pidfile {
        let _ = std::fs::remove_file(p);
    }
}

const DEFAULT_FONT: &str = "/run/current-system/sw/share/X11/fonts/CaskaydiaCoveNerdFontMono-Regular.ttf";

/// The show: the usual running order, or one fixed scene (--lettering).
fn make_show(a: &Args, cols: i32, rows: i32) -> Show {
    let opts = a.opts();
    let Some(l) = a.kv.get("lettering") else { return Show::new(cols, rows, opts, 0.0) };
    let what = match l.as_str() {
        "none" => show::Lettering::None,
        "clock" => show::Lettering::Clock,
        "logo" => show::Lettering::Logo,
        _ => die("--lettering: none, logo or clock"),
    };
    let name = opts.only.clone().unwrap_or_else(|| die("--lettering needs --effect"));
    let enter: f32 = a.num("enter", 10.0f32);
    let hold: f32 = a.num("hold", 20.0f32);
    let exit: f32 = a.num("exit", 8.0f32);
    let tm = fx::Tm { enter, hold: enter + hold, len: enter + hold + exit };
    Show::fixed(cols, rows, opts, &name, what, tm, 0.0).unwrap_or_else(|| die("unknown effect"))
}

fn record(a: &Args) {
    let out = a.out.clone().unwrap_or_else(|| die("record: where to? (OUT.mp4 or OUT.png)"));
    let font_path = a.kv.get("font").cloned().or_else(|| std::env::var("FORGE_SCREENSAVER_FONT").ok()).unwrap_or_else(|| DEFAULT_FONT.into());
    // 13 pt at 96 dpi, as in the screensaver window
    let px: f32 = a.num("font-px", 17.33f32);
    let (cw, chh) = raster::Raster::cell_size(&font_path, px).unwrap_or_else(|| die(&format!("cannot read font {font_path}")));
    let (sw, sh) = a.wh("screen").unwrap_or((3440, 1440));
    let cols: usize = a.num("cols", sw / cw);
    let rows: usize = a.num("rows", sh / chh);
    let fps: f32 = a.num("fps", 30.0f32);
    let speed: f32 = a.num("speed", 1.0f32);
    let png = out.ends_with(".png");
    let mut show = make_show(a, cols as i32, rows as i32);
    let seconds: f32 = a.num("seconds", show.scene_len() / speed);
    let at: f32 = a.num("at", 0.0f32);
    let mut r = raster::Raster::new(&font_path, px, cols, rows).unwrap_or_else(|e| die(&e));
    let (w, h) = (r.width(), r.height());
    let (ow, oh) = a.wh("size").unwrap_or((w, h));
    let scale = format!("scale={ow}:{oh}:flags=lanczos");
    let mut args: Vec<String> = ["-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s"].iter().map(|s| s.to_string()).collect();
    args.push(format!("{w}x{h}"));
    args.extend(["-r".into(), format!("{fps}"), "-i".into(), "-".into(), "-vf".into(), scale]);
    if png {
        args.extend(["-frames:v".into(), "1".into()]);
    } else {
        args.extend(["-c:v", "libx264", "-preset", "medium", "-crf", "27", "-pix_fmt", "yuv420p", "-movflags", "+faststart"].iter().map(|s| s.to_string()));
    }
    args.push(out.clone());
    let mut ff = std::process::Command::new("ffmpeg").args(&args).stdin(std::process::Stdio::piped()).spawn().unwrap_or_else(|e| die(&format!("ffmpeg: {e}")));
    let mut stdin = ff.stdin.take().unwrap();
    let mut cv = Canvas::new(cols as i32, rows as i32, util::Rgb(0, 0, 0));
    let sim_dt = 1.0 / fps * speed;
    // run up to the requested moment at 30 steps a second
    let mut now = 0.0f32;
    let step = (1.0 / 30.0f32).min(sim_dt);
    while now + step <= at {
        show.frame(now, step, &mut cv);
        now += step;
    }
    let frames = if png { 1 } else { (seconds * fps).round().max(1.0) as usize };
    for _ in 0..frames {
        show.frame(now, sim_dt, &mut cv);
        r.draw(&cv);
        if stdin.write_all(&r.fb).is_err() {
            break;
        }
        now += sim_dt;
    }
    drop(stdin);
    let ok = ff.wait().map(|s| s.success()).unwrap_or(false);
    if !r.missing.is_empty() {
        let mut m: Vec<char> = r.missing.iter().copied().collect();
        m.sort();
        eprintln!("forge-screensaver-run: not in the font: {}", m.iter().collect::<String>());
    }
    if !ok {
        die("ffmpeg failed");
    }
    eprintln!("{out}: {} ({cols}x{rows} cells, {frames} frames)", show.name);
}

fn frames(a: &Args) {
    let cols: i32 = a.num("cols", 160);
    let rows: i32 = a.num("rows", 48);
    let fps: f32 = a.num("fps", 30.0f32);
    let mut show = make_show(a, cols, rows);
    let seconds: f32 = a.num("seconds", show.scene_len());
    let mut cv = Canvas::new(cols, rows, util::Rgb(0, 0, 0));
    let mut diff = term::Diff::new();
    let mut o = std::io::stdout().lock();
    let (mut n, mut bytes) = (0usize, 0usize);
    let t0 = Instant::now();
    let mut now = 0.0;
    while now < seconds {
        show.frame(now, 1.0 / fps, &mut cv);
        let b = diff.frame(&cv);
        bytes += b.len();
        let _ = o.write_all(b);
        now += 1.0 / fps;
        n += 1;
    }
    let _ = o.flush();
    eprintln!("{}: {n} frames, {:.1} KiB per frame, {:.2} ms per frame", show.name, bytes as f32 / n.max(1) as f32 / 1024.0, t0.elapsed().as_secs_f32() * 1000.0 / n.max(1) as f32);
}
