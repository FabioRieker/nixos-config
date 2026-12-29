//! The shortcuts panel, v3b's layout with motion: a chosen row whose keys
//! press down and light up, a wave of presses when a tab opens, rows that
//! slide in on a tab change and a faint drift of embers beside the title.

use super::*;

pub const HINT: &str = "←/→ o 1-0 pestaña · ↑/↓ elegir · Esc cierra";

pub struct State {
    pub tab: usize,
    pub sel: usize,
    pub tab_t: f32,
    pub sel_t: f32,
}

impl State {
    pub fn new() -> State {
        State { tab: 0, sel: 0, tab_t: 0.0, sel_t: -10.0 }
    }
    pub fn set_tab(&mut self, tab: usize, t: f32) {
        if tab != self.tab {
            self.tab = tab;
            self.sel = 0;
            self.tab_t = t;
            self.sel_t = -10.0;
        }
    }
    pub fn step_tab(&mut self, d: i32, t: f32) {
        let n = TABS.len() as i32;
        self.set_tab((self.tab as i32 + d).rem_euclid(n) as usize, t);
    }
    pub fn step_sel(&mut self, d: i32, n: usize, t: f32) {
        if n > 0 {
            let s = (self.sel as i32 + d).clamp(0, n as i32 - 1) as usize;
            if s != self.sel {
                self.sel = s;
                self.sel_t = t;
            }
        }
    }
}

/// A keycap: ╭───╮ │ Q │ ╰───╯. `lit` glows in the accent colour; `press`
/// (0 up … 1 down) sinks it: the face darkens into the accent and the
/// lower edge thins from a shadow to a line.
fn keycap(f: &mut Frame, pal: &Palette, x: i32, y: i32, label: &str, lit: f32, press: f32, a: f32) {
    let lw = label.chars().count() as i32;
    let w = lw + 4;
    let edge = pal.main.readable(pal.bg, 4.5);
    let glow = pal.main.lerp(Rgb(255, 255, 255), 0.35);
    let border = edge.lerp(glow, lit);
    let low = edge.lerp(pal.bg, 0.55 - 0.25 * lit);
    let label_c = pal.text.readable(pal.bg, 9.0).lerp(Rgb(255, 255, 255), 0.4 * lit);
    let face = pal.bg.lerp(pal.main, 0.22 * lit + 0.18 * press);
    f.put(x, y, '╭', border, a);
    f.put(x + w - 1, y, '╮', border, a);
    for k in 1..w - 1 {
        f.put(x + k, y, if press > 0.5 { '─' } else { '─' }, border.lerp(pal.bg, 0.35 * press), a);
    }
    for k in 1..w - 1 {
        f.tint(x + k, y + 1, face, a);
    }
    f.put(x, y + 1, '│', border, a);
    f.put(x + w - 1, y + 1, '│', border.lerp(low, 0.5), a);
    f.text(x + 2, y + 1, label, label_c, a);
    // up: a thick shadow edge; down: a thin line, the key has sunk
    let (l, m, r) = if press > 0.5 { ('╰', '─', '╯') } else { ('╰', '▀', '╯') };
    f.put(x, y + 2, l, low, a);
    f.put(x + w - 1, y + 2, r, low, a);
    for k in 1..w - 1 {
        f.put(x + k, y + 2, m, low.lerp(pal.bg, 0.25 * press), a);
    }
}

/// How pressed a key is at `dt` seconds after a press started.
fn pulse(dt: f32) -> f32 {
    if dt < 0.0 {
        0.0
    } else {
        smooth(0.0, 0.05, dt) * (1.0 - smooth(0.14, 0.26, dt))
    }
}

/// The faint strip right of the title: a slow shimmer (≤ 10 %) and a few
/// embers drifting up; it never reaches the logo.
fn header_strip(f: &mut Frame, pal: &Palette, x0: i32, x1: i32, y0: i32, y1: i32, t: f32, a: f32) {
    if x1 - x0 < 8 {
        return;
    }
    for y in y0..y1 {
        for x in x0..x1 {
            // fades in from the left edge of the strip
            let edge = smooth(0.0, 12.0, (x - x0) as f32) * smooth(0.0, 6.0, (x1 - x) as f32);
            let v = 0.5 + 0.5 * ((x as f32 * 0.05 + t * 0.35 + y as f32 * 0.6).sin());
            f.tint(x, y, pal.second.lerp(pal.main, 0.3), (0.03 + 0.07 * v) * edge * a);
        }
    }
    for i in 0..9 {
        let x = x0 + 6 + (hf(i, 1, 11) * (x1 - x0 - 12) as f32) as i32;
        let ph = (t * (0.06 + 0.05 * hf(i, 2, 11)) + hf(i, 3, 11)).fract();
        let y = y1 - 1 - (ph * (y1 - y0) as f32) as i32;
        let life = (ph * std::f32::consts::PI).sin();
        let c = pal.main.lerp(pal.bg, 0.3);
        f.put(x + ((t * 0.7 + i as f32).sin() * 1.0) as i32, y, if life > 0.7 { '•' } else { '·' }, c, 0.5 * life * a);
    }
}

/// Draws the panel; returns the number of shortcuts in the tab.
pub fn draw(f: &mut Frame, pal: &Palette, binds: &[Bind], st: &State, logo: &Text, hint: &str, t: f32) -> usize {
    let a = ease_out(t / 0.2);
    // v3b's frame, header and tabs, with no rows
    draw_atajos(f, pal, &[], st.tab, 0, logo, hint, a);
    let (w, h) = (f.w, f.h);
    let lg = logo_grid(logo);
    let lw = lg.first().map(|r| r.len()).unwrap_or(0) as i32;
    let ry = 3 + lg.len() as i32;
    let text_end = lw + 8 + hint.chars().count().max(17) as i32 + 6;
    header_strip(f, pal, text_end, w - 3, 1, ry, t, a);

    let soft = pal.dim.lerp(pal.text, 0.5).readable(pal.bg, 4.6);
    let items = tab_binds(binds, st.tab);
    let top = ry + 2;
    let room = (h - top - 3).max(3);
    let per = (room / 3).max(1);
    let cap = (per * 2) as usize;
    let page = st.sel / cap.max(1);
    let pages = items.len().div_ceil(cap).max(1);
    let shown: Vec<(usize, &Bind)> = items.iter().copied().enumerate().skip(page * cap).take(cap).collect();
    let per = if shown.len() as i32 > per { (shown.len() as i32 + 1) / 2 } else { shown.len() as i32 };
    let cols: Vec<&[(usize, &Bind)]> = shown.chunks(per.max(1) as usize).collect();
    let widths: Vec<(i32, i32)> = cols
        .iter()
        .map(|c| (c.iter().map(|(_, b)| keycaps_width(&b.keys)).max().unwrap_or(8), c.iter().map(|(_, b)| b.desc.chars().count() as i32).max().unwrap_or(8)))
        .collect();
    let gap = 14;
    let span: i32 = widths.iter().map(|(k, d)| k + 3 + d).sum::<i32>() + gap * (widths.len() as i32 - 1);
    // rows slide in from the right and fade in when the tab changes
    let since_tab = t - st.tab_t;
    let slide = ease_out(since_tab / 0.3);
    let ca = a * slide;
    let mut bx = ((w - span) / 2).max(4) + ((1.0 - slide) * 6.0) as i32;
    let y0 = top + ((room - per * 3) / 2).max(0);
    let since_sel = t - st.sel_t;
    for (c, col) in cols.iter().enumerate() {
        let (kw, _) = widths[c];
        for (r, (i, b)) in col.iter().enumerate() {
            let y = y0 + r as i32 * 3;
            let chosen = *i == st.sel;
            // the wave when a tab opens, then the chosen row's own press
            let wave = pulse(since_tab - 0.12 - 0.045 * (c as i32 * per + r as i32) as f32);
            let mine = if chosen { pulse(since_sel) } else { 0.0 };
            let press = wave.max(mine);
            let lit = if chosen { smooth(0.0, 0.12, since_sel.max(since_tab - 0.2)) } else { 0.0 };
            // keys from the left of the column, the text after the widest
            let mut x = bx;
            for (k, label) in keycaps(&b.keys).iter().enumerate() {
                if k > 0 {
                    f.text(x, y + 1, " + ", soft, ca);
                    x += 3;
                }
                keycap(f, pal, x, y, label, lit, press, ca);
                x += label.chars().count() as i32 + 4;
            }
            let dx = bx + kw + 3;
            let base = pal.text.readable(pal.bg, 8.0);
            let bright = pal.main.lerp(Rgb(255, 255, 255), 0.55).readable(pal.bg, 10.0);
            // the description brightens just after the keys go down
            let dl = if chosen { smooth(0.08, 0.25, since_sel.max(since_tab - 0.2)) } else { 0.0 };
            f.text(dx, y + 1, &b.desc, base.lerp(bright, dl), ca);
            if chosen {
                f.put(bx - 3, y + 1, '▸', pal.main.readable(pal.bg, 5.0), ca * lit);
            }
        }
        bx += widths[c].0 + 3 + widths[c].1 + gap;
    }
    if pages > 1 {
        let note = format!(" {} / {} ", page + 1, pages);
        f.text((w - note.chars().count() as i32) / 2, h - 3, &note, soft, a);
    }
    items.len()
}

pub fn run(a: &ui::Args, binds: Vec<Bind>, pal: Palette) {
    term::catch_signals();
    let hold = a.has("hold");
    let until = a.get("until-file").map(String::from);
    let t = term::Term::open();
    let hint = if hold { HINT_HOLD } else { HINT };
    let logo = atajos_logo(a, ui::now_seed());
    let (cols, rows) = term::size().unwrap_or((200, 40));
    let mut f = Frame::new(cols, rows);
    let mut buf = Vec::new();
    let _ = write!(std::io::stdout(), "\x1b]11;#{:02x}{:02x}{:02x}\x07", pal.bg.0, pal.bg.1, pal.bg.2);
    let mut st = State::new();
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
        let n = draw(&mut f, &pal, &binds, &st, &logo, hint, now);
        write_clear(&f, pal.bg, &mut buf);
        t.write(&buf);
        match ui::read_events(40) {
            None => break,
            Some(evs) => {
                let mut close = false;
                for e in evs {
                    match e {
                        Ev::Left | Ev::BackTab => st.step_tab(-1, now),
                        Ev::Right | Ev::Tab => st.step_tab(1, now),
                        Ev::Up => st.step_sel(-1, n, now),
                        Ev::Down => st.step_sel(1, n, now),
                        Ev::Char(c) if ('1'..='9').contains(&c) => st.set_tab((c as usize - '1' as usize).min(TABS.len() - 1), now),
                        Ev::Char('0') => st.set_tab(9, now),
                        Ev::Hover(..) | Ev::Other | Ev::FocusOut | Ev::Click(..) | Ev::Enter => {}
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

/// The recording's walk: down a few rows, two tabs to the right, a row.
pub fn scripted(binds: &[Bind], t: f32) -> State {
    const SCRIPT: [(f32, char); 9] = [(1.5, 'd'), (2.1, 'd'), (2.7, 'd'), (3.3, 'd'), (4.2, 'r'), (5.4, 'd'), (6.0, 'd'), (6.9, 'r'), (8.1, 'd')];
    let mut st = State::new();
    for &(at, c) in SCRIPT.iter() {
        if at > t {
            break;
        }
        let n = tab_binds(binds, st.tab).len();
        match c {
            'd' => st.step_sel(1, n, at),
            'u' => st.step_sel(-1, n, at),
            'r' => st.step_tab(1, at),
            _ => st.step_tab(-1, at),
        }
    }
    st
}

pub const DEMO_SECONDS: f32 = 9.2;
