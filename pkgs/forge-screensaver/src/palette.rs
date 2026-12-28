//! Colours from the current wallpaper: the terminal theme that the
//! wallpaper hook writes (~/.config/kitty/theme.conf, already made readable),
//! held to a near-black background so every scene has contrast.

use crate::util::Rgb;
use std::collections::HashMap;

#[derive(Clone, Debug)]
pub struct Palette {
    /// near-black background, tinted with the wallpaper's darkest colour
    pub bg: Rgb,
    /// the logo / clock face (wallpaper accent, bright)
    pub main: Rgb,
    /// second accent, for gradients
    pub second: Rgb,
    /// a deeper shade of the face, for extrusions and shadows
    pub shade: Rgb,
    pub text: Rgb,
    pub dim: Rgb,
    pub red: Rgb,
    pub green: Rgb,
    pub yellow: Rgb,
    pub blue: Rgb,
    pub magenta: Rgb,
    pub cyan: Rgb,
}

impl Palette {
    pub fn fallback() -> Palette {
        Palette::build(&HashMap::new())
    }

    pub fn load() -> Palette {
        let path = std::env::var("FORGE_SCREENSAVER_THEME").ok().unwrap_or_else(|| {
            let cfg = std::env::var("XDG_CONFIG_HOME")
                .unwrap_or_else(|_| format!("{}/.config", std::env::var("HOME").unwrap_or_default()));
            format!("{cfg}/kitty/theme.conf")
        });
        let mut m = HashMap::new();
        if let Ok(s) = std::fs::read_to_string(&path) {
            for line in s.lines() {
                let l = line.trim();
                // "# forge-wall pry3 #9F5C2A" carries the raw wallpaper colours
                let l = l.strip_prefix("# forge-wall ").unwrap_or(l);
                if l.starts_with('#') {
                    continue;
                }
                let mut it = l.split_whitespace();
                if let (Some(k), Some(v)) = (it.next(), it.next()) {
                    if let Some(c) = Rgb::hex(v) {
                        m.insert(k.to_string(), c);
                    }
                }
            }
        }
        Palette::build(&m)
    }

    fn build(m: &HashMap<String, Rgb>) -> Palette {
        let g = |k: &str, d: Rgb| *m.get(k).unwrap_or(&d);
        let pry1 = g("pry1", g("background", Rgb(8, 12, 26)));
        // background: the wallpaper's darkest colour, held very dark
        let bg = {
            let mx = pry1.max_channel().max(1) as f32;
            let k = (13.0 / mx).min(1.0);
            pry1.scale(k)
        };
        let blue = g("color4", Rgb(120, 159, 226));
        let cyan = g("color6", Rgb(120, 226, 215));
        let magenta = g("color5", Rgb(226, 157, 120));
        let pry4 = g("pry4", magenta);
        let pry3 = g("pry3", blue);
        // the face: the wallpaper's light accent, saturated a little and
        // made clearly readable
        let main = pry4.saturate(1.15).readable(bg, 8.0);
        let second = {
            let s = if pry3.contrast(pry4) < 1.4 { blue } else { pry3 };
            s.saturate(1.2).readable(bg, 4.5)
        };
        let shade = main.lerp(bg, 0.62).saturate(1.1);
        Palette {
            bg,
            main,
            second,
            shade,
            text: g("foreground", Rgb(235, 235, 240)).readable(bg, 10.0),
            dim: g("color8", Rgb(88, 105, 137)).readable(bg, 3.0),
            red: g("color1", Rgb(220, 106, 125)),
            green: g("color2", Rgb(106, 220, 144)),
            yellow: g("color3", Rgb(226, 207, 101)),
            blue,
            magenta,
            cyan,
        }
    }
}
