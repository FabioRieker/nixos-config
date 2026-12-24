"""Keep the wallpaper colours of the bar and the menus readable.

Wallbash takes its colours from the wallpaper, and some wallpapers give a
near-black background with dark text, or a see-through panel over a bright
image. After wallbash writes ~/.config/waybar/theme.css or
~/.config/rofi/theme.rasi, this rewrites the colours in place:

  * backgrounds keep their hue but their lightness is held in a band, and
    they are made nearly opaque so a bright wallpaper does not show through;
  * every text colour is lightened until it reaches WCAG 4.5:1 against the
    background it is drawn on (3:1 for accents and borders).

With --eww OUT, the fixed bar palette is also written as SCSS variables
for the bar's popovers (eww).

With --gtk OUT, the same palette is written as GTK @define-color lines
(the notification centre, swaync).

With --spotify OUT, the palette is written as Spicetify's colour variables.

With --zen OUT, the palette is written as the colours of Zen's workspace
theme (JSON, read by the browser's startup script, see browser.nix).

With --install DEST, the fixed FILE is also copied to DEST (the bar reads
DEST, so it sees one finished palette instead of two steps).

Every file is written whole: a temporary file next to it, then a rename,
so a reader (or a run that is killed half way) never sees it empty. An empty
or unreadable FILE changes nothing.

Usage: forge-contrast [--eww OUT] [--gtk OUT] [--zen OUT] [--spotify OUT] [--install DEST] FILE...
"""

import colorsys
import json
import os
import re
import sys

BG_L = (0.13, 0.22)  # HSL lightness band for panel backgrounds
BG_S = 0.45  # cap saturation so the panels stay calm
BG_ALPHA = 0.88
TEXT = 4.5  # WCAG AA for body text
ACCENT = 3.0


def lum(rgb):
    def ch(c):
        c /= 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4

    r, g, b = (ch(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def hls(rgb):
    return colorsys.rgb_to_hls(*(c / 255 for c in rgb))


def rgb(h, l, s):
    return tuple(round(c * 255) for c in colorsys.hls_to_rgb(h, l, s))


def clamp_bg(c):
    h, l, s = hls(c)
    return rgb(h, min(max(l, BG_L[0]), BG_L[1]), min(s, BG_S))


def readable(fg, bg, ratio):
    """Lighten fg (keeping its hue) until it reaches ratio against bg."""
    h, l, s = hls(fg)
    out = fg
    while contrast(out, bg) < ratio and l < 1:
        l = min(1.0, l + 0.02)
        out = rgb(h, l, s)
    return out


def on(fg, bg, ratio):
    """Text drawn on a light or dark fill: go dark or light, whichever works."""
    if contrast(fg, bg) >= ratio:
        return fg
    h, _, s = hls(fg)
    dark = rgb(h, 0.12, min(s, 0.4))
    light = rgb(h, 0.94, min(s, 0.3))
    return dark if contrast(dark, bg) >= contrast(light, bg) else light


def over(c, a, under):
    """The colour c at alpha a, drawn over under."""
    return tuple(round(x * a + y * (1 - a)) for x, y in zip(c, under))


# --- the two file formats ----------------------------------------------------

CSS = re.compile(r"@define-color\s+([\w-]+)\s+rgba\((\d+),\s*(\d+),\s*(\d+),\s*([\d.]+)\);")
RASI = re.compile(r"^(\s*)([\w-]+):(\s*)#([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?;", re.M)


def read(text):
    cols = {}
    for m in CSS.finditer(text):
        cols[m[1]] = ((int(m[2]), int(m[3]), int(m[4])), float(m[5]))
    for m in RASI.finditer(text):
        a = int(m[5], 16) / 255 if m[5] else 1.0
        cols[m[2]] = (tuple(int(m[4][i : i + 2], 16) for i in (0, 2, 4)), a)
    return cols


def write(text, cols):
    def css(m):
        if m[1] not in cols:
            return m[0]
        (r, g, b), a = cols[m[1]]
        return f"@define-color {m[1]} rgba({r},{g},{b},{a:g});"

    def rasi(m):
        if m[2] not in cols:
            return m[0]
        (r, g, b), a = cols[m[2]]
        return f"{m[1]}{m[2]}:{m[3]}#{r:02X}{g:02X}{b:02X}{round(a * 255):02X};"

    return RASI.sub(rasi, CSS.sub(css, text))


def fix(cols):
    if "main-bg" not in cols:
        return cols
    bg = clamp_bg(cols["main-bg"][0])
    cols["main-bg"] = (bg, max(cols["main-bg"][1], BG_ALPHA))
    for name, ratio in (("main-fg", 7.0), ("main-br", ACCENT), ("main-ex", ACCENT)):
        if name in cols:
            cols[name] = (readable(cols[name][0], bg, ratio), max(cols[name][1], 0.9))
    for fill, text in (("wb-act-bg", "wb-act-fg"), ("wb-hvr-bg", "wb-hvr-fg"), ("select-bg", "select-fg")):
        if fill not in cols:
            continue
        c, a = cols[fill]
        # an accent fill has to stand out from the panel...
        c = readable(c, bg, 1.6) if contrast(over(c, a, bg), bg) < 1.6 else c
        # the menus' selection is a solid fill (a see-through one turns muddy
        # over the panel and the wallpaper)
        if fill == "select-bg":
            a = 1.0
        cols[fill] = (c, a)
        # ...and its text has to be readable on it.
        if text in cols:
            cols[text] = (on(cols[text][0], over(c, a, bg), TEXT), max(cols[text][1], 0.95))
    return cols


def eww_scss(cols):
    bg = cols["main-bg"][0]
    fg = cols["main-fg"][0]
    c, a = cols.get("wb-act-bg", (fg, 1.0))
    accent = over(c, max(a, 0.75), bg)
    accent_fg = on(bg, accent, TEXT)
    lines = [f"${n}: rgb({r}, {g}, {b});" for n, (r, g, b) in (("bg", bg), ("fg", fg), ("accent", accent), ("accent-fg", accent_fg))]
    return "// written by forge-contrast from the bar palette\n" + "\n".join(lines) + "\n"


def gtk_css(cols):
    out = ["/* written by forge-contrast from the bar palette */"]
    for line in eww_scss(cols).splitlines()[1:]:
        name, value = line[1:].rstrip(";").split(": ", 1)
        out.append(f"@define-color forge-{name} {value};")
    return "\n".join(out) + "\n"


def hexc(c):
    return "#{:02X}{:02X}{:02X}".format(*c)


def palette(cols):
    """The bar's popover palette: panel, text, accent and a lighter surface."""
    bg = cols["main-bg"][0]
    fg = cols["main-fg"][0]
    c, a = cols.get("wb-act-bg", (fg, 1.0))
    accent = over(c, max(a, 0.75), bg)
    return {
        "bg": bg,
        "fg": fg,
        "accent": accent,
        "accent-fg": on(bg, accent, TEXT),
        "surface": over(fg, 0.08, bg),
        "muted": over(fg, 0.6, bg),
    }


def zen_theme(cols):
    """Zen's own workspace theme (its gradient engine) in the bar's hue.

    Three stops, as Zen's picker makes them: the panel hue a little lighter
    (Zen lays it over its dark base, so it comes out near the bar's glass),
    the panel itself, and a touch of the accent. Zen adds its grain and
    the see-through window; the accent becomes Zen's accent colour."""
    p = palette(cols)
    h, l, s_ = hls(p["bg"])
    lift = rgb(h, min(l + 0.12, 0.36), min(max(s_, 0.25), 0.5))
    tint = over(p["accent"], 0.35, p["bg"])
    return json.dumps(
        {
            "colors": [list(lift), list(p["bg"]), list(tint)],
            "accent": hexc(p["accent"]),
            # the same palette for the web pages that are restyled
            "page": {k: hexc(v) for k, v in p.items()},
            "opacity": 0.6,
            "texture": 0.15,
        }
    ) + "\n"


def spotify_css(cols):
    """Spicetify's colour variables from the bar palette (Spotify's own
    sheet and the Sleek theme read them)."""
    p = palette(cols)
    bg, fg, acc = p["bg"], p["fg"], p["accent"]
    raised = over(fg, 0.08, bg)
    hover = over(fg, 0.14, bg)
    deep = over((0, 0, 0), 0.25, bg)
    slots = {
        "text": fg, "subtext": p["muted"], "main": bg, "main-elevated": raised,
        "main-secondary": raised, "highlight": hover, "highlight-elevated": over(fg, 0.2, bg),
        "sidebar": deep, "player": deep, "card": raised, "shadow": (0, 0, 0),
        "selected-row": fg, "button": acc, "button-active": readable(acc, bg, 4.5),
        "button-secondary": p["muted"], "button-disabled": hover, "nav-active": hover,
        "nav-active-text": fg, "play-button": acc, "playback-bar": acc, "tab-active": hover,
        "notification": raised, "notification-error": (224, 108, 117), "misc": p["muted"],
    }
    lines = []
    for n, c in slots.items():
        lines.append(f"--spice-{n}: {hexc(c)};")
        lines.append(f"--spice-rgb-{n}: {c[0]},{c[1]},{c[2]};")
    return "/* written by forge-contrast from the bar palette */\n:root {\n" + "\n".join(lines) + "\n}\n"


def put(path, text):
    """Write path in one step, mode 644, never leaving it empty."""
    d = os.path.dirname(path) or "."
    os.makedirs(d, exist_ok=True)
    tmp = os.path.join(d, f".{os.path.basename(path)}.{os.getpid()}.tmp")
    try:
        with open(tmp, "w") as f:
            f.write(text)
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def main(args):
    out = {}
    while len(args) >= 2 and args[0] in ("--eww", "--gtk", "--zen", "--spotify", "--install"):
        out[args[0][2:]] = args[1]
        args = args[2:]
    eww, gtk, install = out.get("eww"), out.get("gtk"), out.get("install")
    for p in args:
        try:
            with open(p) as f:
                text = f.read()
        except OSError as e:
            print(f"forge-contrast: {e}", file=sys.stderr)
            continue
        if not text.strip():
            print(f"forge-contrast: {p} is empty, left as it is", file=sys.stderr)
            continue
        cols = fix(read(text))
        new = write(text, cols)
        if new != text:
            put(p, new)
        if install:
            put(install, new)
        if eww and "main-bg" in cols and "main-fg" in cols:
            put(eww, eww_scss(cols))
        if gtk and "main-bg" in cols and "main-fg" in cols:
            put(gtk, gtk_css(cols))
        if out.get("zen") and "main-bg" in cols and "main-fg" in cols:
            put(out["zen"], zen_theme(cols))
        if out.get("spotify") and "main-bg" in cols and "main-fg" in cols:
            put(out["spotify"], spotify_css(cols))


if __name__ == "__main__":
    main(sys.argv[1:])
