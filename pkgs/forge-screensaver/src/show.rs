//! The running order: scenes alternate between the logo and the clock,
//! each told by an effect drawn at random (never the same twice in a row).

use crate::canvas::Canvas;
use crate::font::{self, Content, Style, Text};
use crate::fx::{self, Burst, Effect, Scene, Tm};
use crate::palette::Palette;
use crate::util::*;

pub struct Opts {
    /// the logo of the current scene
    pub style: Style,
    /// the logos to take turns with (one each logo scene, at random)
    pub styles: Vec<Style>,
    pub only: Option<String>,
    /// Some(true): clock scenes only, Some(false): logo only
    pub kind: Option<bool>,
    pub seed: u64,
    /// a fixed starting time (seconds since the epoch) that then runs with
    /// the show's own time (recordings); None: the real time
    pub clock_base: Option<f64>,
    pub palette: Palette,
}

/// What a fixed scene (the intro, a wallpaper) shows.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Lettering {
    None,
    Logo,
    Clock,
}

pub struct Show {
    /// a fixed scene: this effect, this lettering, these times, again and
    /// again (None: the usual running order)
    fixed: Option<(&'static str, Lettering, Tm)>,
    cols: i32,
    rows: i32,
    opts: Opts,
    rng: Rng,
    bag: Vec<&'static str>,
    last: &'static str,
    next_clock: bool,
    scene: Scene,
    effect: Box<dyn Effect>,
    tm: Tm,
    t0: f32,
    hm: (u32, u32),
    burst: Option<Burst>,
    pub name: &'static str,
    count: u64,
}

pub struct Now {
    pub hh: u32,
    pub mm: u32,
    pub wday: u32,
    pub mday: u32,
    pub mon: u32,
}

pub fn epoch() -> f64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs_f64()).unwrap_or(0.0)
}

pub fn local_time(at: f64) -> Now {
    let tt = at as libc::time_t;
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    unsafe { libc::localtime_r(&tt, &mut tm) };
    Now { hh: tm.tm_hour as u32, mm: tm.tm_min as u32, wday: tm.tm_wday as u32, mday: tm.tm_mday as u32, mon: tm.tm_mon as u32 }
}

fn content(clock: bool, at: f64) -> (Content, (u32, u32)) {
    if !clock {
        return (Content::Logo, (99, 99));
    }
    let n = local_time(at);
    (Content::Clock { hh: n.hh, mm: n.mm, date: font::date_es(n.wday, n.mday, n.mon) }, (n.hh, n.mm))
}

pub fn area(clock: bool, cols: i32, rows: i32) -> (f32, f32, f32, f32) {
    let (c, r) = (cols as f32, rows as f32);
    if clock {
        (c / 2.0, r * 0.45, c * 0.62, r * 0.34)
    } else {
        (c / 2.0, r * 0.47, c * 0.82, r * 0.36)
    }
}

pub fn lettering(clock: bool, style: Style, cols: i32, rows: i32, at: f64) -> (Text, Content, (u32, u32)) {
    let (c, hm) = content(clock, at);
    (font::build(&c, style, cols, rows, area(clock, cols, rows)), c, hm)
}

fn make_scene(cols: i32, rows: i32, opts: &Opts, clock: bool, seed: u64, at: f64) -> (Scene, (u32, u32)) {
    let (text, c, hm) = lettering(clock, opts.style, cols, rows, at);
    let style = opts.style;
    let alpha = vec![1.0; text.glyphs.len()];
    (
        Scene {
            cols,
            rows,
            pal: opts.palette.clone(),
            text,
            style,
            clock,
            seed,
            alpha,
            version: 0,
            relayout: Box::new(move |a| font::build(&c, style, cols, rows, a)),
        },
        hm,
    )
}

impl Show {
    pub fn new(cols: i32, rows: i32, opts: Opts, now: f32) -> Show {
        let mut rng = Rng::new(opts.seed);
        let next_clock = opts.kind.unwrap_or(false);
        let at = opts.clock_base.map(|b| b + now as f64).unwrap_or_else(epoch);
        let (scene, hm) = make_scene(cols, rows, &opts, next_clock, rng.u64(), at);
        let tm = Tm { enter: 1.0, hold: 2.0, len: 3.0 };
        let effect = fx::make("disolver", &scene, tm).unwrap();
        let mut s = Show { fixed: None, cols, rows, opts, rng, bag: Vec::new(), last: "", next_clock, scene, effect, tm, t0: now, hm, burst: None, name: "", count: 0 };
        s.start(now);
        s
    }

    /// One effect over and over with fixed times: the login intro (a short
    /// scene) or a wallpaper (a long hold). `Lettering::None` leaves the
    /// scene without text.
    pub fn fixed(cols: i32, rows: i32, opts: Opts, name: &str, what: Lettering, tm: Tm, now: f32) -> Option<Show> {
        let name: &'static str = fx::LIST.iter().find(|(n, _)| *n == name)?.0;
        let mut o = opts;
        o.kind = Some(what == Lettering::Clock);
        let mut s = Show::new(cols, rows, o, now);
        s.fixed = Some((name, what, tm));
        s.start(now);
        Some(s)
    }

    fn pick(&mut self) -> &'static str {
        if let Some(o) = &self.opts.only {
            if let Some(&(n, _)) = fx::LIST.iter().find(|(n, _)| n == o) {
                return n;
            }
        }
        if self.bag.is_empty() {
            self.bag = fx::LIST.iter().map(|(n, _)| *n).collect();
            for i in (1..self.bag.len()).rev() {
                let j = self.rng.below(i + 1);
                self.bag.swap(i, j);
            }
            if self.bag.last() == Some(&self.last) {
                let l = self.bag.len();
                self.bag.swap(0, l - 1);
            }
        }
        self.bag.pop().unwrap()
    }

    /// Start the next scene at time `now`.
    pub fn start(&mut self, now: f32) {
        let clock = self.opts.kind.unwrap_or(self.next_clock);
        self.next_clock = !clock;
        if !clock && self.opts.styles.len() > 1 {
            let n = self.opts.styles.len();
            let mut s = self.opts.styles[self.rng.below(n)];
            if s == self.opts.style && self.count > 0 {
                s = self.opts.styles[(self.opts.styles.iter().position(|&x| x == s).unwrap_or(0) + 1 + self.rng.below(n - 1)) % n];
            }
            self.opts.style = s;
        }
        let seed = self.rng.u64() ^ self.count;
        self.count += 1;
        let at = self.clock_at(now);
        let (mut scene, hm) = make_scene(self.cols, self.rows, &self.opts, clock, seed, at);
        let enter = self.rng.range(9.0, 11.0);
        let hold = enter + self.rng.range(9.0, 12.0) + if clock { 3.0 } else { 0.0 };
        let len = hold + self.rng.range(7.0, 9.0);
        let mut tm = Tm { enter, hold, len };
        let name = match self.fixed {
            Some((n, what, t)) => {
                tm = t;
                if what == Lettering::None {
                    scene.text = font::Text::empty(self.cols, self.rows, area(false, self.cols, self.rows));
                    scene.alpha.clear();
                    let (cols, rows) = (self.cols, self.rows);
                    scene.relayout = Box::new(move |a| font::Text::empty(cols, rows, a));
                }
                n
            }
            None => self.pick(),
        };
        self.effect = fx::make(name, &scene, tm).unwrap();
        self.name = name;
        self.last = name;
        self.scene = scene;
        self.tm = tm;
        self.t0 = now;
        self.hm = hm;
        self.burst = None;
    }

    pub fn resize(&mut self, cols: i32, rows: i32, now: f32) {
        self.cols = cols;
        self.rows = rows;
        // restart the same kind of scene at the new size
        self.next_clock = self.scene.clock;
        self.start(now);
    }

    fn clock_at(&self, now: f32) -> f64 {
        self.opts.clock_base.map(|b| b + now as f64).unwrap_or_else(epoch)
    }

    pub fn scene_len(&self) -> f32 {
        self.tm.len
    }

    pub fn frame(&mut self, now: f32, dt: f32, cv: &mut Canvas) {
        let mut t = now - self.t0;
        if t >= self.tm.len {
            self.start(now);
            t = 0.0;
        }
        // the clock: a new minute re-forms the digits that changed
        if self.scene.clock && t >= self.tm.enter && t < self.tm.hold {
            let at = self.clock_at(now);
            let n = local_time(at);
            if (n.hh, n.mm) != self.hm {
                let (text, c, hm) = lettering(true, self.opts.style, self.cols, self.rows, at);
                let old_s = format!("{:02}:{:02}", self.hm.0, self.hm.1);
                let new_s = format!("{:02}:{:02}", hm.0, hm.1);
                let mut slots: Vec<u16> = old_s.chars().zip(new_s.chars()).enumerate().filter(|(_, (a, b))| a != b).map(|(i, _)| i as u16).collect();
                if let (Content::Clock { .. }, true) = (&c, hm.0 == 0 && hm.1 == 0) {
                    slots.push(5); // the date line
                }
                let seed = self.rng.u64();
                let burst = Burst::new(&self.scene, &self.scene.text, &text, slots, t, seed);
                let (style, cols, rows) = (self.opts.style, self.cols, self.rows);
                self.scene.relayout = Box::new(move |a| font::build(&c, style, cols, rows, a));
                self.scene.alpha = vec![1.0; text.glyphs.len()];
                self.scene.text = text;
                self.scene.version += 1;
                self.burst = Some(burst);
                self.hm = hm;
            }
        }
        if let Some(b) = &self.burst {
            for i in 0..self.scene.alpha.len() {
                self.scene.alpha[i] = b.alpha(t, i).unwrap_or(1.0);
            }
        }
        cv.bg = self.scene.pal.bg;
        cv.clear();
        self.effect.draw(&self.scene, t, dt, cv);
        if let Some(b) = &mut self.burst {
            b.draw(&self.scene, t, dt, cv);
            if b.done(t) {
                self.burst = None;
                self.scene.alpha.iter_mut().for_each(|a| *a = 1.0);
            }
        }
        let k = smooth(0.0, 0.6, t) * (1.0 - smooth(self.tm.len - 0.9, self.tm.len, t));
        cv.fade(k);
    }
}
