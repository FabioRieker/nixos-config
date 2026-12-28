//! Thumbnails, made and decoded off the main thread.
//!
//! Each wallpaper's thumbnail is a 512 px rounded square in
//! ~/.cache/hyde/forge-wall, named after the md5 of "path|size|mtime" (the
//! same names the old shell picker used, so its cache is reused). Missing
//! ones are rendered with ImageMagick (a video without a poster: its first
//! frame through ffmpegthumbnailer). Workers decode them at display size and
//! hand raw pixels to the main loop, which only wraps them in a texture.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::time::UNIX_EPOCH;

use gtk::glib;

use crate::data::{cache_dir, is_video};

/// Size the thumbnails are decoded at (device pixels).
pub const DECODE: i32 = 320;

pub struct Job {
    pub id: u64,
    pub generation: u64,
    pub picture: PathBuf,
}

pub struct Done {
    pub id: u64,
    pub width: i32,
    pub height: i32,
    pub stride: usize,
    pub alpha: bool,
    pub pixels: glib::Bytes,
}

pub struct Pool {
    tx: mpsc::Sender<Job>,
    pub generation: Arc<AtomicU64>,
}

impl Pool {
    pub fn new(done: async_channel::Sender<Done>) -> Pool {
        let (tx, rx) = mpsc::channel::<Job>();
        let rx = Arc::new(Mutex::new(rx));
        let generation = Arc::new(AtomicU64::new(0));
        let workers = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(4).clamp(2, 6);
        for _ in 0..workers {
            let rx = rx.clone();
            let done = done.clone();
            let gen = generation.clone();
            std::thread::spawn(move || loop {
                let job = match rx.lock().unwrap().recv() {
                    Ok(j) => j,
                    Err(_) => return,
                };
                // a screen that is no longer shown does not need its pictures
                if job.generation != gen.load(Ordering::Relaxed) {
                    continue;
                }

                if let Some(d) = load(&job) {
                    if done.send_blocking(d).is_err() {
                        return;
                    }
                }
            });
        }
        Pool { tx, generation }
    }

    pub fn next_generation(&self) -> u64 {
        self.generation.fetch_add(1, Ordering::Relaxed) + 1
    }

    pub fn request(&self, job: Job) {
        let _ = self.tx.send(job);
    }
}

pub fn thumb_path(picture: &Path) -> Option<PathBuf> {
    let meta = fs::metadata(picture).ok()?;
    let mtime = meta.modified().ok()?.duration_since(UNIX_EPOCH).ok()?.as_secs();
    let key = format!("{}|{}|{}\n", picture.display(), meta.len(), mtime);
    let sum = glib::compute_checksum_for_string(glib::ChecksumType::Md5, &key)?;
    Some(cache_dir().join(format!("{sum}.png")))
}

fn render(src: &Path, out: &Path) -> bool {
    let tag = out.file_stem().unwrap_or_default().to_string_lossy().into_owned();
    let _ = fs::create_dir_all(cache_dir());
    let mut frame = None;
    let mut src = src.to_path_buf();
    if is_video(&src) {
        let f = std::env::temp_dir().join(format!("forge-wall-{tag}.png"));
        let ok = Command::new("ffmpegthumbnailer")
            .args(["-s", "640", "-t", "15", "-i"])
            .arg(&src)
            .arg("-o")
            .arg(&f)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if !ok {
            return false;
        }
        src = f.clone();
        frame = Some(f);
    }
    let tmp = cache_dir().join(format!("{tag}.{}.tmp.png", std::process::id()));
    let ok = Command::new("magick")
        .arg(format!("{}[0]", src.display()))
        .args(["-thumbnail", "512x512^", "-gravity", "center", "-extent", "512x512", "(", "-size", "512x512",
            "xc:none", "-fill", "white", "-draw", "roundrectangle 0,0 511,511 40,40", ")", "-alpha", "set",
            "-compose", "DstIn", "-composite"])
        .arg(&tmp)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    if let Some(f) = frame {
        let _ = fs::remove_file(f);
    }
    ok && fs::rename(&tmp, out).is_ok()
}

fn load(job: &Job) -> Option<Done> {
    let thumb = thumb_path(&job.picture)?;
    if fs::metadata(&thumb).map(|m| m.len() == 0).unwrap_or(true) && !render(&job.picture, &thumb) {
        return None;
    }
    let (w, h, rgba) = decode_png(&thumb)?;
    let (dw, dh, px) = shrink(w, h, &rgba, DECODE as usize);
    Some(Done {
        id: job.id,
        width: dw as i32,
        height: dh as i32,
        stride: dw * 4,
        alpha: true,
        pixels: glib::Bytes::from_owned(px),
    })
}

/// The thumbnail as 8-bit RGBA. (gdk-pixbuf would do, but its loaders run
/// in a sandboxed helper process now, far too slow for a grid.)
fn decode_png(path: &Path) -> Option<(usize, usize, Vec<u8>)> {
    decode_png_from(std::io::BufReader::new(fs::File::open(path).ok()?))
}

fn decode_png_from<R: std::io::BufRead + std::io::Seek>(input: R) -> Option<(usize, usize, Vec<u8>)> {
    let mut dec = png::Decoder::new(input);
    dec.set_transformations(png::Transformations::normalize_to_color8() | png::Transformations::ALPHA);
    let mut reader = dec.read_info().ok()?;
    let mut buf = vec![0; reader.output_buffer_size()?];
    let info = reader.next_frame(&mut buf).ok()?;
    buf.truncate(info.buffer_size());
    let (w, h) = (info.width as usize, info.height as usize);
    let rgba = match info.color_type {
        png::ColorType::Rgba => buf,
        png::ColorType::GrayscaleAlpha => buf.chunks(2).flat_map(|p| [p[0], p[0], p[0], p[1]]).collect(),
        _ => return None,
    };
    Some((w, h, rgba))
}

/// Area-average downscale so the longer side is at most `max` pixels.
fn shrink(w: usize, h: usize, src: &[u8], max: usize) -> (usize, usize, Vec<u8>) {
    if w <= max && h <= max {
        return (w, h, src.to_vec());
    }
    let s = w.max(h) as f64 / max as f64;
    let (dw, dh) = (((w as f64) / s).round() as usize, ((h as f64) / s).round() as usize);
    let mut out = vec![0u8; dw * dh * 4];
    for dy in 0..dh {
        let (y0, y1) = (dy as f64 * s, ((dy + 1) as f64 * s).min(h as f64));
        for dx in 0..dw {
            let (x0, x1) = (dx as f64 * s, ((dx + 1) as f64 * s).min(w as f64));
            let mut acc = [0f64; 4];
            let mut total = 0f64;
            let mut y = y0.floor() as usize;
            while (y as f64) < y1 {
                let wy = ((y + 1) as f64).min(y1) - (y as f64).max(y0);
                let mut x = x0.floor() as usize;
                while (x as f64) < x1 {
                    let wx = ((x + 1) as f64).min(x1) - (x as f64).max(x0);
                    let wgt = wx * wy;
                    let i = (y * w + x) * 4;
                    // premultiply so transparent corners do not darken the edge
                    let a = src[i + 3] as f64;
                    acc[0] += src[i] as f64 * a * wgt;
                    acc[1] += src[i + 1] as f64 * a * wgt;
                    acc[2] += src[i + 2] as f64 * a * wgt;
                    acc[3] += a * wgt;
                    total += wgt;
                    x += 1;
                }
                y += 1;
            }
            let o = (dy * dw + dx) * 4;
            if acc[3] > 0.0 {
                out[o] = (acc[0] / acc[3]).round() as u8;
                out[o + 1] = (acc[1] / acc[3]).round() as u8;
                out[o + 2] = (acc[2] / acc[3]).round() as u8;
            }
            out[o + 3] = (acc[3] / total).round() as u8;
        }
    }
    (dw, dh, out)
}

/// Renders every missing thumbnail (forge-wallpicker --warm).
pub fn warm(pictures: &[PathBuf]) {
    for p in pictures {
        if let Some(t) = thumb_path(p) {
            if !t.exists() {
                render(p, &t);
            }
        }
    }
}

/// How good a picture is as a category cover, from its cached thumbnail:
/// bright enough to read and with some contrast (a mostly black frame
/// scores low). None when the thumbnail is not rendered yet.
pub fn cover_score(picture: &Path) -> Option<f64> {
    let (w, h, px) = decode_png(&thumb_path(picture)?)?;
    let (mut n, mut sum, mut sq, mut dark) = (0f64, 0f64, 0f64, 0f64);
    // every 4th pixel each way is plenty
    for y in (0..h).step_by(4) {
        for x in (0..w).step_by(4) {
            let i = (y * w + x) * 4;
            if px[i + 3] < 128 {
                continue; // rounded corners
            }
            let l = (0.2126 * px[i] as f64 + 0.7152 * px[i + 1] as f64 + 0.0722 * px[i + 2] as f64) / 255.0;
            n += 1.0;
            sum += l;
            sq += l * l;
            if l < 0.08 {
                dark += 1.0;
            }
        }
    }
    if n == 0.0 {
        return None;
    }
    let mean = sum / n;
    let sd = (sq / n - mean * mean).max(0.0).sqrt();
    Some(mean.min(0.6) + sd - 0.8 * dark / n)
}

/// A picture upright and at most `max` pixels on its longer side, as 8-bit
/// RGBA, for the framing view (a video without a poster: its first frame).
pub fn preview(picture: &Path, max: u32) -> Option<(usize, usize, Vec<u8>)> {
    let mut src = picture.to_path_buf();
    let mut frame = None;
    if is_video(&src) {
        let f = std::env::temp_dir().join(format!("forge-wall-preview-{}.png", std::process::id()));
        let ok = Command::new("ffmpegthumbnailer")
            .args(["-s", "0", "-t", "15", "-i"])
            .arg(&src)
            .arg("-o")
            .arg(&f)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if !ok {
            return None;
        }
        src = f.clone();
        frame = Some(f);
    }
    let out = Command::new("magick")
        .arg(format!("{}[0]", src.display()))
        .args(["-auto-orient", "-resize", &format!("{max}x{max}>"), "-depth", "8", "png:-"])
        .stderr(Stdio::null())
        .output();
    if let Some(f) = frame {
        let _ = fs::remove_file(f);
    }
    let out = out.ok().filter(|o| o.status.success())?;
    decode_png_from(std::io::Cursor::new(out.stdout))
}
