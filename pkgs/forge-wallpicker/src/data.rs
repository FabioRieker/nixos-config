//! What the picker shows: categories, wallpapers, favourites and settings,
//! all read from plain folders and files.
//!
//!   ~/Pictures/Wallpapers/<Category>/            still wallpapers
//!   ~/Pictures/Wallpapers/Favorites/             links to favourites
//!   ~/Pictures/Wallpapers-Animated/<Theme>/      videos, each with a poster
//!                                                (<name>.jpg) beside it
//!   ~/Pictures/Wallpapers-Animated/ASCII/        ASCII wallpapers (.ascii),
//!                                                posters beside them too
//!   ~/Pictures/Wallpapers/<Theme>-animated/      older place for videos
//!   ~/.config/forge/wallpaper.toml               settings (forge-wallsettings)

use std::collections::HashSet;
use std::fs;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};

pub const FAVORITES: &str = "Favorites";
const IMAGES: &[&str] = &["jpg", "jpeg", "png", "webp", "gif", "bmp"];
/// animated wallpapers: videos, and the ASCII ones (a scene of the
/// screensaver drawn live, forge-screensaver walls) that play the same way
const VIDEOS: &[&str] = &["mp4", "webm", "mkv", "mov", "ascii"];

pub fn home() -> PathBuf {
    PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| "/".into()))
}

fn env_dir(var: &str, fallback: &str) -> PathBuf {
    std::env::var(var).map(PathBuf::from).unwrap_or_else(|_| home().join(fallback))
}

pub fn root() -> PathBuf {
    std::env::var("FORGE_WALLPAPERS")
        .map(PathBuf::from)
        .unwrap_or_else(|_| home().join("Pictures/Wallpapers"))
}

pub fn animated_root() -> PathBuf {
    std::env::var("FORGE_WALLPAPERS_ANIMATED")
        .map(PathBuf::from)
        .unwrap_or_else(|_| home().join("Pictures/Wallpapers-Animated"))
}

pub fn cache_dir() -> PathBuf {
    env_dir("XDG_CACHE_HOME", ".cache").join("hyde/forge-wall")
}

pub fn config_dir() -> PathBuf {
    env_dir("XDG_CONFIG_HOME", ".config")
}

pub fn state_dir() -> PathBuf {
    env_dir("XDG_STATE_HOME", ".local/state")
}

fn ext(p: &Path) -> String {
    p.extension().and_then(|e| e.to_str()).unwrap_or("").to_ascii_lowercase()
}

pub fn is_video(p: &Path) -> bool {
    VIDEOS.contains(&ext(p).as_str())
}

fn is_image(p: &Path) -> bool {
    IMAGES.contains(&ext(p).as_str())
}

/// One wallpaper: the file to apply and the picture its thumbnail comes from
/// (the poster for a video, when there is one).
#[derive(Clone, Debug)]
pub struct Wallpaper {
    pub path: PathBuf,
    pub picture: PathBuf,
    pub name: String,
    pub video: bool,
}

/// The wallpapers of one folder, sorted by name. A picture that is the
/// poster of a video next to it (same name) is not a wallpaper of its own.
pub fn list_dir(dir: &Path) -> Vec<Wallpaper> {
    let Ok(rd) = fs::read_dir(dir) else { return vec![] };
    let mut files: Vec<PathBuf> = rd
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.is_file() && (is_image(p) || is_video(p)))
        .collect();
    files.sort_by_key(|p| p.file_name().map(|n| n.to_string_lossy().to_lowercase()));
    let video_stems: HashSet<String> = files
        .iter()
        .filter(|p| is_video(p))
        .filter_map(|p| p.file_stem().map(|s| s.to_string_lossy().into_owned()))
        .collect();
    files
        .iter()
        .filter(|p| {
            is_video(p) || !video_stems.contains(&*p.file_stem().unwrap_or_default().to_string_lossy())
        })
        .map(|p| {
            let video = is_video(p);
            let picture = if video { poster_of(p).unwrap_or_else(|| p.clone()) } else { p.clone() };
            Wallpaper {
                path: p.clone(),
                picture,
                name: pretty(&p.file_stem().unwrap_or_default().to_string_lossy()),
                video,
            }
        })
        .collect()
}

fn poster_of(video: &Path) -> Option<PathBuf> {
    ["jpg", "jpeg", "png", "webp"]
        .iter()
        .map(|e| video.with_extension(e))
        .find(|p| p.is_file())
}

/// "StarWars" -> "Star Wars", "the-shire_lotr" -> "The shire lotr", and a
/// few names spelled the way people know them.
pub fn pretty(raw: &str) -> String {
    match raw {
        "HunterXHunter" | "HxH" | "hxh" => return "Hunter x Hunter".into(),
        "Ghibli" => return "Studio Ghibli".into(),
        "StarWars" => return "Star Wars".into(),
        "LOTR" | "Lotr" => return "The Lord of the Rings".into(),
        "Theme" => return "Current theme".into(),
        _ => {}
    }
    let mut out = String::new();
    let mut prev_lower = false;
    for c in raw.chars() {
        if c == '-' || c == '_' {
            if !out.ends_with(' ') {
                out.push(' ');
            }
            prev_lower = false;
            continue;
        }
        if c.is_uppercase() && prev_lower {
            out.push(' ');
        }
        prev_lower = c.is_lowercase() || c.is_ascii_digit();
        out.push(c);
    }
    let out = out.trim().to_string();
    let mut cs = out.chars();
    match cs.next() {
        Some(f) => f.to_uppercase().collect::<String>() + cs.as_str(),
        None => out,
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum Source {
    Favorites,
    Folder(PathBuf),
    Theme(PathBuf),
    Animated(Vec<PathBuf>),
}

#[derive(Clone, Debug)]
pub struct Category {
    pub key: String,
    pub label: String,
    pub source: Source,
    pub items: Vec<Wallpaper>,
}

impl Category {
    fn load(key: &str, label: String, source: Source) -> Category {
        let items = match &source {
            Source::Favorites => list_dir(&root().join(FAVORITES)),
            Source::Folder(d) | Source::Theme(d) => list_dir(d),
            Source::Animated(dirs) => dirs.iter().flat_map(|d| list_dir(d)).collect(),
        };
        Category { key: key.to_string(), label, source, items }
    }
}

fn subdirs(dir: &Path) -> Vec<(String, PathBuf)> {
    let Ok(rd) = fs::read_dir(dir) else { return vec![] };
    let mut v: Vec<(String, PathBuf)> = rd
        .flatten()
        .filter(|e| e.path().is_dir())
        .map(|e| (e.file_name().to_string_lossy().into_owned(), e.path()))
        .filter(|(n, _)| !n.starts_with('.'))
        .collect();
    v.sort_by_key(|(n, _)| n.to_lowercase());
    v
}

fn theme_wallpapers() -> Option<PathBuf> {
    let staterc = fs::read_to_string(state_dir().join("hyde/staterc")).ok()?;
    let name = staterc
        .lines()
        .find_map(|l| l.strip_prefix("HYDE_THEME="))?
        .trim_matches('"')
        .to_string();
    let dir = config_dir().join("hyde/themes").join(name).join("wallpapers");
    dir.is_dir().then_some(dir)
}

/// The home screen: favourites, every folder, the current theme's own set.
pub fn categories() -> Vec<Category> {
    let mut out = vec![Category::load(FAVORITES, "Favorites".into(), Source::Favorites)];
    for (name, path) in subdirs(&root()) {
        if name == FAVORITES || name.ends_with("-animated") {
            continue;
        }
        let c = Category::load(&name, pretty(&name), Source::Folder(path));
        if !c.items.is_empty() {
            out.push(c);
        }
    }
    if let Some(dir) = theme_wallpapers() {
        let c = Category::load("Theme", pretty("Theme"), Source::Theme(dir));
        if !c.items.is_empty() {
            out.push(c);
        }
    }
    out
}

/// The animated themes: Wallpapers-Animated/<Theme> plus the older
/// Wallpapers/<Theme>-animated folders, merged by name.
pub fn animated_themes() -> Vec<Category> {
    let mut by_name: Vec<(String, Vec<PathBuf>)> = vec![];
    let mut add = |name: String, path: PathBuf| match by_name.iter_mut().find(|(n, _)| *n == name) {
        Some((_, v)) => v.push(path),
        None => by_name.push((name, vec![path])),
    };
    for (name, path) in subdirs(&animated_root()) {
        add(name, path);
    }
    for (name, path) in subdirs(&root()) {
        if let Some(n) = name.strip_suffix("-animated") {
            add(n.to_string(), path);
        }
    }
    by_name.sort_by_key(|(n, _)| n.to_lowercase());
    by_name
        .into_iter()
        .map(|(name, dirs)| Category::load(&name, pretty(&name), Source::Animated(dirs)))
        .filter(|c| c.items.iter().any(|w| w.video))
        .collect()
}

// ---------------------------------------------------------------- favourites

fn canon(p: &Path) -> PathBuf {
    fs::canonicalize(p).unwrap_or_else(|_| p.to_path_buf())
}

/// The originals the favourite links point at.
pub fn favourite_set() -> HashSet<PathBuf> {
    let Ok(rd) = fs::read_dir(root().join(FAVORITES)) else { return HashSet::new() };
    rd.flatten().map(|e| canon(&e.path())).collect()
}

pub fn is_favourite(set: &HashSet<PathBuf>, w: &Wallpaper) -> bool {
    set.contains(&canon(&w.path))
}

/// Adds or removes a favourite; true when it is one afterwards. Favourites
/// are links to the original (and to its poster, for a video); removing one
/// removes only the links.
pub fn toggle_favourite(w: &Wallpaper) -> std::io::Result<bool> {
    let dir = root().join(FAVORITES);
    let target = canon(&w.path);
    let poster = (w.video && w.picture != w.path).then(|| canon(&w.picture));
    let mut removed = false;
    if let Ok(rd) = fs::read_dir(&dir) {
        for e in rd.flatten() {
            let c = canon(&e.path());
            if c == target || Some(&c) == poster.as_ref() {
                if e.path().symlink_metadata().map(|m| m.file_type().is_symlink()).unwrap_or(false) {
                    fs::remove_file(e.path())?;
                    removed = c == target || removed;
                }
            }
        }
    }
    if removed {
        return Ok(false);
    }
    fs::create_dir_all(&dir)?;
    let link_for = |p: &Path| -> PathBuf {
        let name = p.file_name().unwrap_or_default();
        let plain = dir.join(name);
        if !plain.exists() && plain.symlink_metadata().is_err() {
            return plain;
        }
        let parent = p.parent().and_then(|d| d.file_name()).unwrap_or_default();
        dir.join(format!("{}-{}", parent.to_string_lossy(), name.to_string_lossy()))
    };
    let link = link_for(&target);
    symlink(&target, &link)?;
    if let Some(p) = poster {
        // the poster keeps the video's name, so it is found beside it
        let stem = link.file_stem().unwrap_or_default().to_string_lossy().into_owned();
        let pl = dir.join(format!("{}.{}", stem, ext(&p)));
        let _ = symlink(&p, pl);
    }
    Ok(true)
}

// ------------------------------------------------------------------ settings

/// ~/.config/forge/wallpaper.toml, the same keys forge-wallsettings and
/// forge-slideshow use (one "key = value" per line).
pub struct Settings {
    path: PathBuf,
}

pub const DEFAULTS: &str = "# Wallpaper settings, written by the wallpaper picker (SUPER+SHIFT+W, Settings).
slideshow = false
interval = 30          # minutes
categories = \"all\"     # \"all\", \"current\", \"Favorites\" or folder names separated by commas
order = \"random\"       # random or sequential
transition = \"auto\"    # auto (fade from the picker, wipe for next/previous), grow, wipe, fade, random
duration = 0.7         # seconds
animated = false       # animated wallpapers in the slideshow
pause_fullscreen = true # animated wallpapers pause while a window is fullscreen
pause_games = true     # ... and with a game or game mode (forge-wallpause)
pause_covered = true   # ... and while windows cover the whole screen
anim_fps = \"native\"    # frame rate of animated wallpapers: native, 60, 30, 24 or 15
anim_hwdec = true      # decode animated wallpapers on the graphics card
ascii_fps = 20         # frame rate of ASCII wallpapers: 10, 15, 20 or 30
ascii_transition = false # change wallpapers through fine ASCII grain (forge-walltrans)
ascii_transition_style = \"grano\" # grano (soft grain) or barrido (a sweeping line)
";

impl Settings {
    pub fn open() -> Settings {
        let dir = config_dir().join("forge");
        let path = dir.join("wallpaper.toml");
        if fs::metadata(&path).map(|m| m.len() == 0).unwrap_or(true) {
            let _ = fs::create_dir_all(&dir);
            let _ = fs::write(&path, DEFAULTS);
        }
        Settings { path }
    }

    pub fn get(&self, key: &str) -> String {
        let text = fs::read_to_string(&self.path).unwrap_or_default();
        let from = |t: &str| {
            t.lines().find_map(|l| {
                let (k, v) = l.split_once('=')?;
                (k.trim() == key).then(|| v.split('#').next().unwrap_or("").trim().trim_matches('"').to_string())
            })
        };
        from(&text).or_else(|| from(DEFAULTS)).unwrap_or_default()
    }

    pub fn put(&self, key: &str, value: &str) {
        let v = if value == "true" || value == "false" || value.parse::<f64>().is_ok() {
            value.to_string()
        } else {
            format!("\"{value}\"")
        };
        let text = fs::read_to_string(&self.path).unwrap_or_default();
        let mut found = false;
        let mut out: Vec<String> = text
            .lines()
            .map(|l| match l.split_once('=') {
                Some((k, rest)) if k.trim() == key => {
                    found = true;
                    let comment = rest.find('#').map(|i| format!(" {}", &rest[i..])).unwrap_or_default();
                    format!("{key} = {v}{comment}")
                }
                _ => l.to_string(),
            })
            .collect();
        if !found {
            out.push(format!("{key} = {v}"));
        }
        let _ = fs::write(&self.path, out.join("\n") + "\n");
        self.write_env();
    }

    pub fn reset(&self) {
        let _ = fs::write(&self.path, DEFAULTS);
        self.write_env();
    }

    /// wallpaper.env carries the transition to HyDE's wallpaper script.
    fn write_env(&self) {
        let mut env = format!("wallTransDuration={}\n", self.get("duration"));
        let t = self.get("transition");
        if t != "auto" {
            env += &format!("FORGE_WALL_TRANSITION={t}\n");
        }
        let _ = fs::write(self.path.with_file_name("wallpaper.env"), env);
    }
}

/// HyDE's colour mode (0 theme, 1 from the wallpaper, 2 dark, 3 light).
pub fn colour_mode() -> u8 {
    fs::read_to_string(state_dir().join("hyde/staterc"))
        .ok()
        .and_then(|t| {
            t.lines()
                .find_map(|l| l.strip_prefix("enableWallDcol="))
                .and_then(|v| v.trim_matches('"').parse().ok())
        })
        .unwrap_or(1)
}

pub fn set_colour_mode(m: u8) {
    let path = state_dir().join("hyde/staterc");
    let Ok(text) = fs::read_to_string(&path) else { return };
    let out: Vec<String> = text
        .lines()
        .map(|l| if l.starts_with("enableWallDcol=") { format!("enableWallDcol=\"{m}\"") } else { l.to_string() })
        .collect();
    if fs::write(&path, out.join("\n") + "\n").is_ok() {
        let _ = std::process::Command::new("hyde-shell").arg("theme.switch.sh").spawn();
    }
}

/// Covers picked by `--warm` (see thumbs::cover_score), one "key<TAB>path"
/// per line, kept in the thumbnail cache.
fn covers_file() -> PathBuf {
    cache_dir().join("covers.tsv")
}

pub fn read_covers() -> std::collections::HashMap<String, PathBuf> {
    fs::read_to_string(covers_file())
        .unwrap_or_default()
        .lines()
        .filter_map(|l| l.split_once('\t'))
        .map(|(k, p)| (k.to_string(), PathBuf::from(p)))
        .collect()
}

pub fn write_covers(covers: &[(String, PathBuf)]) {
    let text: String = covers.iter().map(|(k, p)| format!("{k}\t{}\n", p.display())).collect();
    let _ = fs::create_dir_all(cache_dir());
    let _ = fs::write(covers_file(), text);
}

/// A picture named cover.* (or .cover.*) in the folder wins over the
/// automatic choice.
pub fn cover_file(c: &Category) -> Option<PathBuf> {
    let dirs: Vec<&PathBuf> = match &c.source {
        Source::Folder(d) | Source::Theme(d) => vec![d],
        Source::Animated(ds) => ds.iter().collect(),
        Source::Favorites => return None,
    };
    dirs.iter().find_map(|d| {
        IMAGES
            .iter()
            .flat_map(|e| [d.join(format!("cover.{e}")), d.join(format!(".cover.{e}"))])
            .find(|p| p.is_file())
    })
}

// ------------------------------------------------------- animated wallpaper

/// What the animated wallpaper costs now: how it decodes (asked from the
/// player, forge-wallapply gives it a socket) and its CPU use over a
/// second. "none playing" when there is none.
pub fn measure_animated() -> String {
    use std::io::{BufRead, BufReader, Write};
    let uid = fs::metadata("/proc/self").map(|m| std::os::unix::fs::MetadataExt::uid(&m)).unwrap_or(0);
    let pid = fs::read_dir("/proc").ok().and_then(|rd| {
        rd.flatten().find_map(|e| {
            let pid: u32 = e.file_name().to_str()?.parse().ok()?;
            let owner = std::os::unix::fs::MetadataExt::uid(&e.metadata().ok()?);
            let cmd = fs::read(e.path().join("cmdline")).ok()?;
            let first = cmd.split(|b| *b == 0).next()?;
            (owner == uid && first.ends_with(b"/bin/mpvpaper")).then_some(pid)
        })
    });
    let Some(pid) = pid else { return "none playing".into() };
    let stat = |pid: u32| -> Option<(char, u64)> {
        let s = fs::read_to_string(format!("/proc/{pid}/stat")).ok()?;
        let rest = &s[s.rfind(')')? + 2..];
        let f: Vec<&str> = rest.split_whitespace().collect();
        Some((f.first()?.chars().next()?, f.get(11)?.parse::<u64>().ok()? + f.get(12)?.parse::<u64>().ok()?))
    };
    let Some((state, t0)) = stat(pid) else { return "none playing".into() };
    if state == 'T' {
        return "paused".into();
    }
    let ipc = env_dir("XDG_RUNTIME_DIR", "/tmp").join("forge/wallanim-ipc");
    let dec = fs::read_to_string(ipc)
        .ok()
        .and_then(|p| std::os::unix::net::UnixStream::connect(p.trim()).ok())
        .and_then(|mut s| {
            s.set_read_timeout(Some(std::time::Duration::from_millis(500))).ok()?;
            s.write_all(b"{\"command\": [\"get_property\", \"hwdec-current\"], \"request_id\": 7}\n").ok()?;
            let mut r = BufReader::new(s);
            let mut line = String::new();
            for _ in 0..20 {
                line.clear();
                r.read_line(&mut line).ok()?;
                if line.contains("\"request_id\":7") {
                    break;
                }
            }
            let v = line.split("\"data\":").nth(1)?;
            Some(v.trim_start().trim_start_matches('"').split(['"', ',', '}']).next()?.to_string())
        });
    let dec = match dec.as_deref() {
        Some("no") | Some("null") | Some("") => "software decoding".to_string(),
        Some(d) => d.to_string(),
        None => "decoder unknown".to_string(),
    };
    std::thread::sleep(std::time::Duration::from_secs(1));
    let Some((_, t1)) = stat(pid) else { return "none playing".into() };
    // USER_HZ is 100 on Linux
    format!("{dec}, {} % CPU", t1.saturating_sub(t0))
}
