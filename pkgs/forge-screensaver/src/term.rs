//! The terminal: raw mode, the alternate screen, and frame output that
//! sends only the cells that changed, inside a synchronized update so a
//! frame is never shown half drawn.

use crate::canvas::{Canvas, Cell};
use crate::util::Rgb;
use std::io::Write;
use std::sync::atomic::{AtomicBool, Ordering};

pub static QUIT: AtomicBool = AtomicBool::new(false);

extern "C" fn on_signal(sig: libc::c_int) {
    QUIT.store(true, Ordering::SeqCst);
    // a second one ends it at once, even if a write is stuck
    unsafe {
        libc::signal(sig, libc::SIG_DFL);
    }
}

pub fn catch_signals() {
    unsafe {
        for s in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
            libc::signal(s, on_signal as *const () as libc::sighandler_t);
        }
    }
}

pub fn size() -> Option<(i32, i32)> {
    let mut ws: libc::winsize = unsafe { std::mem::zeroed() };
    let r = unsafe { libc::ioctl(libc::STDOUT_FILENO, libc::TIOCGWINSZ, &mut ws) };
    (r == 0 && ws.ws_col > 0 && ws.ws_row > 0).then(|| (ws.ws_col as i32, ws.ws_row as i32))
}

/// Writes frames as escape sequences, sending only what changed.
pub struct Diff {
    prev: Vec<Cell>,
    w: i32,
    h: i32,
    pub out: Vec<u8>,
}

fn close(a: Rgb, b: Rgb) -> bool {
    // a change this small is not worth sending (it is never visible)
    (a.0 as i16 - b.0 as i16).abs() <= 2 && (a.1 as i16 - b.1 as i16).abs() <= 2 && (a.2 as i16 - b.2 as i16).abs() <= 2
}

impl Diff {
    pub fn new() -> Diff {
        Diff { prev: Vec::new(), w: 0, h: 0, out: Vec::with_capacity(1 << 20) }
    }

    /// Escape sequences for this frame (empty if nothing changed).
    pub fn frame(&mut self, cv: &Canvas) -> &[u8] {
        self.out.clear();
        let full = cv.w != self.w || cv.h != self.h;
        if full {
            self.prev = vec![Cell { ch: '\0', fg: Rgb(1, 2, 3), bg: Rgb(3, 2, 1) }; cv.cells.len()];
            self.w = cv.w;
            self.h = cv.h;
        }
        let (mut fg, mut bg): (Option<Rgb>, Option<Rgb>) = (None, None);
        let mut pos: Option<(i32, i32)> = None;
        let mut any = false;
        for y in 0..cv.h {
            for x in 0..cv.w {
                let i = (y * cv.w + x) as usize;
                let c = cv.cells[i];
                let p = &mut self.prev[i];
                let visible_fg = c.ch != ' ';
                let same = p.ch == c.ch && close(p.bg, c.bg) && (!visible_fg || close(p.fg, c.fg));
                if same {
                    continue;
                }
                if !any {
                    self.out.extend_from_slice(b"\x1b[?2026h");
                    any = true;
                }
                if pos != Some((x, y)) {
                    let _ = write!(self.out, "\x1b[{};{}H", y + 1, x + 1);
                }
                if bg != Some(c.bg) {
                    let _ = write!(self.out, "\x1b[48;2;{};{};{}m", c.bg.0, c.bg.1, c.bg.2);
                    bg = Some(c.bg);
                }
                if visible_fg && fg != Some(c.fg) {
                    let _ = write!(self.out, "\x1b[38;2;{};{};{}m", c.fg.0, c.fg.1, c.fg.2);
                    fg = Some(c.fg);
                }
                let mut buf = [0u8; 4];
                self.out.extend_from_slice(c.ch.encode_utf8(&mut buf).as_bytes());
                *p = c;
                pos = Some((x + 1, y));
            }
        }
        if any {
            self.out.extend_from_slice(b"\x1b[?2026l");
        }
        &self.out
    }
}

pub struct Term {
    orig: Option<libc::termios>,
}

pub enum Input {
    Nothing,
    Quit,
    FocusOut,
}

impl Term {
    pub fn open() -> Term {
        let mut t: libc::termios = unsafe { std::mem::zeroed() };
        let orig = if unsafe { libc::tcgetattr(libc::STDIN_FILENO, &mut t) } == 0 {
            let o = t;
            unsafe {
                libc::cfmakeraw(&mut t);
                libc::tcsetattr(libc::STDIN_FILENO, libc::TCSANOW, &t);
            }
            Some(o)
        } else {
            None
        };
        // alternate screen, no cursor, no wrapping, focus and mouse reports
        let mut o = std::io::stdout();
        let _ = o.write_all(b"\x1b[?1049h\x1b[?25l\x1b[?7l\x1b[?1004h\x1b[?1003h\x1b[?1006h\x1b[2J");
        let _ = o.flush();
        Term { orig }
    }

    pub fn write(&self, b: &[u8]) {
        if b.is_empty() {
            return;
        }
        let mut o = std::io::stdout().lock();
        let _ = o.write_all(b);
        let _ = o.flush();
    }

    /// Wait up to `ms` for input. Any key or mouse movement ends the show.
    pub fn wait(&self, ms: i32) -> Input {
        let mut fds = libc::pollfd { fd: libc::STDIN_FILENO, events: libc::POLLIN, revents: 0 };
        let r = unsafe { libc::poll(&mut fds, 1, ms.max(0)) };
        if r <= 0 {
            return Input::Nothing;
        }
        if fds.revents & (libc::POLLHUP | libc::POLLERR) != 0 {
            return Input::Quit;
        }
        let mut buf = [0u8; 512];
        let n = unsafe { libc::read(libc::STDIN_FILENO, buf.as_mut_ptr() as *mut libc::c_void, buf.len()) };
        if n <= 0 {
            return Input::Quit;
        }
        let b = &buf[..n as usize];
        let mut rest = b.to_vec();
        // focus-in reports are harmless; focus-out is decided by the caller
        let mut focus_out = false;
        for (pat, out) in [(&b"\x1b[I"[..], false), (&b"\x1b[O"[..], true)] {
            while let Some(p) = rest.windows(3).position(|w| w == pat) {
                rest.drain(p..p + 3);
                focus_out |= out;
            }
        }
        if !rest.is_empty() {
            Input::Quit
        } else if focus_out {
            Input::FocusOut
        } else {
            Input::Nothing
        }
    }

    /// Throw away anything already typed (the first moments after start).
    pub fn drain(&self) {
        while let Input::Quit | Input::FocusOut = self.wait(0) {}
    }
}

impl Drop for Term {
    fn drop(&mut self) {
        let mut o = std::io::stdout();
        let _ = o.write_all(b"\x1b[?1006l\x1b[?1003l\x1b[?1004l\x1b[?7h\x1b[0m\x1b[2J\x1b[?25h\x1b[?1049l");
        let _ = o.flush();
        if let Some(t) = self.orig {
            unsafe {
                libc::tcsetattr(libc::STDIN_FILENO, libc::TCSANOW, &t);
            }
        }
    }
}
