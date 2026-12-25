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

With --kitty OUT, each FILE is instead a kitty colour theme (wallbash's
render of the kitty template): its sixteen ANSI colours are rebuilt and
the result written to OUT. Red, green and yellow keep their hue (tinted a
little toward the wallpaper), blue, magenta and cyan carry the wallpaper's
accents, and every colour reaches 4.5:1 against the terminal background
(the dim grey, colour 8, 3:1), with a margin for the see-through window.
--check-kitty FILE prints the lowest contrasts and fails under those.

With --install DEST, the fixed FILE is also copied to DEST (the bar reads
DEST, so it sees one finished palette instead of two steps).

Every file is written whole: a temporary file next to it, then a rename,
so a reader (or a run that is killed half way) never sees it empty. An empty
or unreadable FILE changes nothing.

Usage: forge-contrast [--eww OUT] [--gtk OUT] [--zen OUT] [--spotify OUT] [--install DEST] FILE...
       forge-contrast --kitty OUT FILE
       forge-contrast --check-kitty FILE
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


# --- the terminal's sixteen colours (kitty) -----------------------------------

KITTY_LINE = re.compile(r"^(\w+)[ \t]+#([0-9A-Fa-f]{6})[ \t]*$", re.M)
KITTY_WALL = re.compile(r"^# forge-wall[ \t]+(\w+)[ \t]+#([0-9A-Fa-f]{6})[ \t]*$", re.M)
# kitty draws its background at 0.72 over the wallpaper: a margin over the
# plain WCAG ratios keeps text readable where the picture shows through
MARGIN = 1.15
SEMANTIC = {1: 0.0, 2: 130 / 360, 3: 45 / 360}  # red, green, yellow keep their meaning
MIN_HUE = 40 / 360  # blue, magenta and cyan are told apart at a glance
SEMANTIC_GAP = 30 / 360  # ...and from red, green and yellow


def unhex(h):
    return tuple(int(h[i : i + 2], 16) for i in (0, 2, 4))


def hue_dist(a, b):
    d = abs(a - b) % 1.0
    return min(d, 1.0 - d)


def toward(h, target, most):
    """Hue h turned at most `most` (fraction of the circle) toward target."""
    d = (target - h + 0.5) % 1.0 - 0.5
    return (h + max(-most, min(most, d))) % 1.0


def solve(h, s, l0, bg, ratio):
    """The colour of hue h and saturation s nearest lightness l0 that reaches
    ratio against bg: lighter on a dark background, darker on a light one."""
    dark = lum(bg) < 0.18
    l = l0
    c = rgb(h, l, s)
    while contrast(c, bg) < ratio and 0.0 < l < 1.0:
        l = min(1.0, l + 0.01) if dark else max(0.0, l - 0.01)
        c = rgb(h, l, s)
    return c, l


def accent_hues(wall, base, taken):
    """Three hues for blue, magenta and cyan: the wallpaper's own colours, the
    most saturated first, at least MIN_HUE apart and clear of the hues in
    taken (red, green, yellow); when the wallpaper has fewer distinct hues,
    neighbours of its main one fill in."""

    def clear(h):
        return all(hue_dist(h, t) >= SEMANTIC_GAP for t in taken)

    def nearest_clear(h):
        for step in range(181):
            for d in (step, -step):
                x = (h + d / 360) % 1.0
                if clear(x):
                    return x
        return h

    hues = []
    for h, _, s in sorted((hls(c) for c in wall), key=lambda x: -x[2]):
        # a wallpaper colour that sits on red, green or yellow is moved off
        # it a little; one that would have to move far is left out
        x = nearest_clear(h)
        if hue_dist(x, h) > 20 / 360:
            continue
        h = x
        if s >= 0.15 and all(hue_dist(h, y) >= MIN_HUE for y in hues):
            hues.append(h)
        if len(hues) == 3:
            return hues
    if not hues:
        hues.append(nearest_clear(base))
    h0 = hues[0]
    for off in (-45, 45, -90, 90, -135, 135, 180, -60, 60, -120, 120):
        h = (h0 + off / 360) % 1.0
        if clear(h) and all(hue_dist(h, y) >= MIN_HUE for y in hues):
            hues.append(h)
        if len(hues) == 3:
            break
    return hues


def ansi(bg, wall):
    """The sixteen colours for a terminal background bg and the wallpaper's
    colours wall: red/green/yellow keep their hue, tinted toward the wallpaper;
    blue/magenta/cyan are its accents; every colour reaches WCAG 4.5:1 (dim
    grey 3:1) against bg, with MARGIN."""
    dark = lum(bg) < 0.18
    bh, _, bs = hls(bg)
    sats = [hls(c)[2] for c in wall if hls(c)[2] >= 0.15]
    # the wallpaper's main hue: its most saturated colour
    main_h = hls(max(wall, key=lambda c: hls(c)[2]))[0] if sats else bh
    text = TEXT * MARGIN
    out = {}
    taken = []
    # 1-3: fixed hue, turned a little toward the wallpaper, calm saturation
    for i, h in SEMANTIC.items():
        h = toward(h, main_h, (6 if i == 3 else 10) / 360)
        taken.append(h)
        s = 0.62 if i != 3 else 0.68
        c, l = solve(h, s, 0.64 if dark else 0.36, bg, text)
        out[i] = c
        out[i + 8] = solve(h, min(s + 0.08, 0.8), l + 0.08 if dark else l - 0.06, bg, text)[0]
    # 4-6: the wallpaper's accents
    # (and not the olive/lime between yellow and green either: next to them
    # it reads as a muddy copy of both)
    for i, h in zip((4, 5, 6), accent_hues(wall, bh, taken + [80 / 360])):
        # as calm as the wallpaper, but never grey
        s = min(max(max(sats or [0.4]), 0.38), 0.65)
        c, l = solve(h, s, 0.68 if dark else 0.34, bg, text)
        out[i] = c
        out[i + 8] = solve(h, s, l + 0.08 if dark else l - 0.06, bg, text)[0]
    # 0/7/8/15: neutrals in the background's hue. On a light background the
    # roles turn round (7 is the dark ink, 0 the paper), so 0 still contrasts
    # with 7 for programs like nmtui.
    ns = min(bs, 0.18)
    out[0] = rgb(bh, 0.12 if dark else 0.92, ns)
    out[7] = solve(bh, ns, 0.82 if dark else 0.25, bg, text)[0]
    out[15] = solve(bh, ns, 0.93 if dark else 0.12, bg, text)[0]
    # dim grey: just past 3:1, so it still reads as dimmer than the text
    out[8] = solve(bh, min(bs, 0.22), 0.30 if dark else 0.62, bg, ACCENT * MARGIN)[0]
    return out


def kitty_theme(text):
    """Wallbash's kitty theme with the sixteen colours rebuilt.

    The forge kitty template carries the wallpaper's colours as
    `# forge-wall NAME #RRGGBB` lines; a file without them (a fixed theme's
    own palette) keeps its colours and only has them lifted to contrast."""
    vals = {m[1]: unhex(m[2]) for m in KITTY_LINE.finditer(text)}
    if "background" not in vals:
        return None
    bg = vals["background"]
    fg = vals.get("foreground", (255, 255, 255))
    wall = [unhex(m[2]) for m in KITTY_WALL.finditer(text)]
    if wall:
        cols = ansi(bg, wall)
    else:
        cols = {}
        for i in range(16):
            c = vals.get(f"color{i}")
            if c is None:
                continue
            ratio = None if i == 0 else ACCENT * MARGIN if i == 8 else TEXT * MARGIN
            if ratio:
                h, l, s = hls(c)
                c = solve(h, s, l, bg, ratio)[0]
            cols[i] = c

    def sub(m):
        if m[1].startswith("color") and m[1][5:].isdigit() and int(m[1][5:]) in cols:
            return f"{m[1]:<11} {hexc(cols[int(m[1][5:])])}"
        if m[1] == "foreground":
            return f"{m[1]:<23} {hexc(readable(fg, bg, 7.0) if lum(bg) < 0.18 else fg)}"
        return m[0]

    new = KITTY_LINE.sub(sub, text)
    missing = [i for i in range(16) if i in cols and not re.search(rf"^color{i}\s", new, re.M)]
    if missing:
        new += "\n" + "".join(f"color{i:<6} {hexc(cols[i])}\n" for i in missing)
    if not new.startswith("# written by forge-contrast"):
        new = "# written by forge-contrast from the wallpaper palette (kitty reloads it on SIGUSR1)\n" + new
    return new


def kitty_check(text):
    """Lowest contrast of colours 1-7/9-15 and of 8 against the background."""
    vals = {m[1]: unhex(m[2]) for m in KITTY_LINE.finditer(text)}
    bg = vals["background"]
    body = min(contrast(vals[f"color{i}"], bg) for i in (*range(1, 8), *range(9, 16)))
    return body, contrast(vals["color8"], bg)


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
    if len(args) == 2 and args[0] == "--check-kitty":
        with open(args[1]) as f:
            body, dim = kitty_check(f.read())
        print(f"colours 1-7/9-15 >= {body:.2f}:1, colour 8 {dim:.2f}:1")
        return 0 if body >= TEXT and dim >= ACCENT else 1
    out = {}
    while len(args) >= 2 and args[0] in ("--eww", "--gtk", "--zen", "--spotify", "--install", "--kitty"):
        out[args[0][2:]] = args[1]
        args = args[2:]
    if "kitty" in out:
        for p in args:
            try:
                with open(p) as f:
                    new = kitty_theme(f.read())
            except OSError as e:
                print(f"forge-contrast: {e}", file=sys.stderr)
                continue
            if new:
                put(out["kitty"], new)
            else:
                print(f"forge-contrast: {p} has no background colour, left as it is", file=sys.stderr)
        return 0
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
    sys.exit(main(sys.argv[1:]))
