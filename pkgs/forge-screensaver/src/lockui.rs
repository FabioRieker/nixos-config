//! The lock screen's state: the screensaver, the password prompt, the
//! check, and a failed attempt. Pure logic (times in seconds), so it can be
//! tested without a compositor or PAM.
//!
//!   Saver --any input--> Prompt --Enter--> Checking --ok--> Unlocked
//!     ^                   |  ^                 |
//!     +-- 20 s idle ------+  +--- delay -- Failed <--wrong--+

/// How long the prompt stays without input before the screensaver returns.
pub const PROMPT_IDLE: f32 = 20.0;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Mode {
    Saver,
    Prompt,
    Checking,
    /// a wrong password; input is ignored until the given time
    Failed { until: f32 },
    Unlocked,
}

#[derive(Debug, PartialEq)]
pub enum Key {
    Text(String),
    Backspace,
    Escape,
    Enter,
    /// a key that types nothing (Shift, arrows...): only wakes the prompt
    Other,
}

pub struct Ui {
    pub mode: Mode,
    pw: String,
    pub last_input: f32,
    pub fails: u32,
    pub caps: bool,
    /// when the prompt last appeared or went away (for the fade)
    pub changed: f32,
}

impl Ui {
    pub fn new() -> Ui {
        Ui { mode: Mode::Saver, pw: String::new(), last_input: 0.0, fails: 0, caps: false, changed: -10.0 }
    }

    /// Characters typed so far (shown as dots).
    pub fn len(&self) -> usize {
        self.pw.chars().count()
    }

    fn clear(&mut self) {
        // overwrite before letting go of the memory (zero bytes are valid
        // UTF-8, so the string stays sound)
        unsafe {
            self.pw.as_bytes_mut().iter_mut().for_each(|b| *b = 0);
        }
        self.pw.clear();
    }

    fn show_prompt(&mut self, now: f32) {
        if self.mode == Mode::Saver {
            self.mode = Mode::Prompt;
            self.changed = now;
        }
    }

    /// The mouse moved or a button was pressed.
    pub fn activity(&mut self, now: f32) {
        if self.mode == Mode::Unlocked {
            return;
        }
        self.show_prompt(now);
        self.last_input = now;
    }

    /// A key press. Returns the password to check when Enter is pressed.
    pub fn key(&mut self, now: f32, k: Key) -> Option<String> {
        match self.mode {
            Mode::Unlocked | Mode::Checking => return None,
            Mode::Failed { until } if now < until => {
                self.last_input = now;
                return None;
            }
            Mode::Failed { .. } => self.mode = Mode::Prompt,
            Mode::Saver => self.show_prompt(now),
            Mode::Prompt => {}
        }
        self.last_input = now;
        match k {
            Key::Text(t) => {
                // printable text only; a password this long is a stuck key
                if self.pw.len() < 512 {
                    self.pw.extend(t.chars().filter(|c| !c.is_control()));
                }
                None
            }
            Key::Backspace => {
                self.pw.pop();
                None
            }
            Key::Escape => {
                self.clear();
                None
            }
            Key::Enter => {
                if self.pw.is_empty() {
                    return None;
                }
                self.mode = Mode::Checking;
                let p = self.pw.clone();
                self.clear();
                Some(p)
            }
            Key::Other => None,
        }
    }

    /// The answer of PAM for the password handed out by `key`.
    pub fn result(&mut self, now: f32, ok: bool) {
        if self.mode != Mode::Checking {
            return;
        }
        if ok {
            self.mode = Mode::Unlocked;
        } else {
            self.fails += 1;
            // a growing pause after each wrong attempt
            let delay = (2.0 * self.fails as f32).min(10.0);
            self.mode = Mode::Failed { until: now + delay };
            self.last_input = now;
        }
    }

    /// Time passes: back to the screensaver after a while without input.
    pub fn tick(&mut self, now: f32) {
        match self.mode {
            Mode::Prompt if now - self.last_input > PROMPT_IDLE => {
                self.clear();
                self.mode = Mode::Saver;
                self.changed = now;
            }
            Mode::Failed { until } if now >= until && now - self.last_input > PROMPT_IDLE => {
                self.mode = Mode::Saver;
                self.changed = now;
            }
            _ => {}
        }
    }

    /// How much of the prompt shows, 0..1 (fading in and out).
    pub fn prompt_alpha(&self, now: f32) -> f32 {
        let k = ((now - self.changed) / 0.35).clamp(0.0, 1.0);
        if self.mode == Mode::Saver {
            1.0 - k
        } else {
            k
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn typed(ui: &mut Ui, now: f32, s: &str) {
        for c in s.chars() {
            ui.key(now, Key::Text(c.to_string()));
        }
    }

    #[test]
    fn starts_as_screensaver() {
        let ui = Ui::new();
        assert_eq!(ui.mode, Mode::Saver);
        assert_eq!(ui.len(), 0);
    }

    #[test]
    fn mouse_shows_prompt_without_typing() {
        let mut ui = Ui::new();
        ui.activity(1.0);
        assert_eq!(ui.mode, Mode::Prompt);
        assert_eq!(ui.len(), 0);
    }

    #[test]
    fn first_key_shows_prompt_and_counts() {
        let mut ui = Ui::new();
        assert_eq!(ui.key(1.0, Key::Text("ñ".into())), None);
        assert_eq!(ui.mode, Mode::Prompt);
        assert_eq!(ui.len(), 1);
    }

    #[test]
    fn utf8_backspace_and_escape() {
        let mut ui = Ui::new();
        typed(&mut ui, 1.0, "añoö€");
        assert_eq!(ui.len(), 5);
        ui.key(1.1, Key::Backspace);
        assert_eq!(ui.len(), 4);
        ui.key(1.2, Key::Escape);
        assert_eq!(ui.len(), 0);
        assert_eq!(ui.mode, Mode::Prompt);
        ui.key(1.3, Key::Text("\u{7f}\n".into()));
        assert_eq!(ui.len(), 0);
    }

    #[test]
    fn enter_hands_out_password_once() {
        let mut ui = Ui::new();
        typed(&mut ui, 1.0, "clave");
        assert_eq!(ui.key(1.5, Key::Enter), Some("clave".into()));
        assert_eq!(ui.mode, Mode::Checking);
        assert_eq!(ui.len(), 0);
        // nothing is taken while checking
        assert_eq!(ui.key(1.6, Key::Text("x".into())), None);
        assert_eq!(ui.key(1.6, Key::Enter), None);
        assert_eq!(ui.len(), 0);
    }

    #[test]
    fn empty_enter_does_nothing() {
        let mut ui = Ui::new();
        ui.activity(1.0);
        assert_eq!(ui.key(1.1, Key::Enter), None);
        assert_eq!(ui.mode, Mode::Prompt);
    }

    #[test]
    fn right_password_unlocks() {
        let mut ui = Ui::new();
        typed(&mut ui, 1.0, "a");
        ui.key(1.0, Key::Enter);
        ui.result(1.2, true);
        assert_eq!(ui.mode, Mode::Unlocked);
        // nothing brings it back
        ui.activity(2.0);
        ui.tick(100.0);
        assert_eq!(ui.mode, Mode::Unlocked);
    }

    #[test]
    fn wrong_password_waits_longer_each_time() {
        let mut ui = Ui::new();
        typed(&mut ui, 1.0, "a");
        ui.key(1.0, Key::Enter);
        ui.result(1.0, false);
        assert_eq!(ui.mode, Mode::Failed { until: 3.0 });
        assert_eq!(ui.fails, 1);
        // typing during the pause is ignored
        ui.key(2.0, Key::Text("b".into()));
        assert_eq!(ui.len(), 0);
        assert_eq!(ui.key(2.5, Key::Enter), None);
        // afterwards the prompt takes input again
        ui.key(3.1, Key::Text("b".into()));
        assert_eq!(ui.mode, Mode::Prompt);
        assert_eq!(ui.len(), 1);
        ui.key(3.2, Key::Enter);
        ui.result(3.2, false);
        assert_eq!(ui.mode, Mode::Failed { until: 7.2 });
    }

    #[test]
    fn result_without_check_is_ignored() {
        let mut ui = Ui::new();
        ui.result(1.0, true);
        assert_eq!(ui.mode, Mode::Saver);
        ui.activity(1.0);
        ui.result(1.0, true);
        assert_eq!(ui.mode, Mode::Prompt);
    }

    #[test]
    fn idle_prompt_returns_to_screensaver_and_forgets() {
        let mut ui = Ui::new();
        typed(&mut ui, 1.0, "abc");
        ui.tick(1.0 + PROMPT_IDLE - 0.5);
        assert_eq!(ui.mode, Mode::Prompt);
        ui.tick(1.0 + PROMPT_IDLE + 0.5);
        assert_eq!(ui.mode, Mode::Saver);
        assert_eq!(ui.len(), 0);
    }

    #[test]
    fn checking_never_times_out() {
        let mut ui = Ui::new();
        typed(&mut ui, 1.0, "a");
        ui.key(1.0, Key::Enter);
        ui.tick(1000.0);
        assert_eq!(ui.mode, Mode::Checking);
    }

    #[test]
    fn fade_goes_both_ways() {
        let mut ui = Ui::new();
        assert_eq!(ui.prompt_alpha(0.0), 0.0);
        ui.activity(1.0);
        assert!(ui.prompt_alpha(1.1) > 0.0 && ui.prompt_alpha(1.1) < 1.0);
        assert_eq!(ui.prompt_alpha(2.0), 1.0);
        ui.tick(1.0 + PROMPT_IDLE + 1.0);
        assert_eq!(ui.prompt_alpha(1.0 + PROMPT_IDLE + 3.0), 0.0);
    }
}
