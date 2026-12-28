#!/usr/bin/env bash
# Wallpapers cut to the screen size, so awww never resizes a large picture
# while it draws a transition (the library has 4K to 8K images).
#
#   forge-wallscale get FILE    print the screen-sized copy of FILE, or FILE
#                               itself if there is none yet (one is made in
#                               the background for next time)
#   forge-wallscale all         make the missing copies for the whole library
#   forge-wallscale adjust FILE print FILE's framing: MODE X Y ZOOM
#   forge-wallscale frame SRC OUT WxH [MODE X Y ZOOM]
#                               make one copy (no screen or settings needed)
#
# A picture fills the screen and is cut evenly around its centre (a 16:9
# picture on the 21:9 screen loses an eighth at the top and the bottom).
# Each wallpaper can be framed differently in the picker (Alt+A), saved in
# ~/.config/forge/wallpaper-adjust, one line per file:
#   mode=fill x=0.5 y=0.3 zoom=1.2<TAB>/path/to/the/picture
#   mode   fill (cover the screen) or fit (the whole picture, over a blurred
#          copy of itself instead of black bars)
#   x, y   where the cut sits in the part that does not fit, 0 = left/top,
#          0.5 = centred, 1 = right/bottom
#   zoom   1 or more
# Other keys on a line belong to other settings and are kept.
set -u

root="$HOME/Pictures/Wallpapers"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/forge/wallscaled"
adjust_file="${FORGE_WALL_ADJUST:-${XDG_CONFIG_HOME:-$HOME/.config}/forge/wallpaper-adjust}"

# The largest monitor, in physical pixels.
size() {
  local s
  # (Hyprland's placeholder output while the screen is off does not count:
  # a copy made for it would be shown enlarged once the screen is back)
  s=$(hyprctl -j monitors 2>/dev/null | jq -r 'map(select(.name != "FALLBACK")) | max_by(.width * .height) | "\(.width)x\(.height)"' 2>/dev/null)
  [[ "$s" =~ ^[0-9]+x[0-9]+$ ]] || s=3440x1440
  echo "$s"
}

# FILE's framing as "MODE X Y ZOOM", the default when none is saved or a
# value is out of range.
adjust_of() {
  local line=""
  [ -f "$adjust_file" ] && line=$(awk -F'\t' -v p="$1" '$2 == p { a = $1 } END { print a }' "$adjust_file")
  awk -v l="$line" 'BEGIN {
    m = "fill"; x = 0.5; y = 0.5; z = 1
    n = split(l, f, " ")
    for (i = 1; i <= n; i++) {
      k = f[i]; sub(/=.*/, "", k); v = f[i]; sub(/^[^=]*=/, "", v)
      num = (v ~ /^[0-9]*\.?[0-9]+$/)
      if (k == "mode" && (v == "fill" || v == "fit")) m = v
      else if (k == "x" && num && v + 0 <= 1) x = v + 0
      else if (k == "y" && num && v + 0 <= 1) y = v + 0
      else if (k == "zoom" && num && v + 0 >= 1 && v + 0 <= 8) z = v + 0
    }
    printf "%s %.3f %.3f %.3f\n", m, x, y, z
  }'
}

is_default() { [ "$1" = "fill 0.500 0.500 1.000" ]; }

target() { # FILE SIZE FRAMING
  local key
  # keyed by the real file, so a link to it (Favorites) shares its copy
  key=$(stat -Lc '%n|%s|%Y' "$(readlink -f "$1")" | md5sum | cut -c1-16)
  if is_default "$3"; then
    echo "$cache/$key-$2-q97.jpg"
  else
    echo "$cache/$key-$2-$(printf '%s' "$3" | md5sum | cut -c1-8)-q97.jpg"
  fi
}

scalable() {
  case "${1,,}" in
    *.jpg | *.jpeg | *.png | *.webp) return 0 ;;
    *) return 1 ;;
  esac
}

# The picture's size once turned upright (EXIF orientation).
dims() {
  magick identify -ping -format '%w %h %[orientation]\n' "${1}[0]" 2>/dev/null | head -1 |
    awk '{ if ($3 ~ /^(Left|Right)/) print $2, $1; else print $1, $2 }'
}

# What to cut and where it goes: "fill CW CH CX CY" or
# "fit CW CH CX CY FW FH" (the part of the picture shown, then its size on
# screen for fit). Plain arithmetic on the sizes, kept apart for the tests.
geometry() { # W H SW SH MODE X Y ZOOM
  awk -v w="$1" -v h="$2" -v sw="$3" -v sh="$4" -v m="$5" -v x="$6" -v y="$7" -v z="$8" '
    function r(v) { return int(v + 0.5) }
    BEGIN {
      if (m == "fit") s = (sw / w < sh / h ? sw / w : sh / h) * z
      else s = (sw / w > sh / h ? sw / w : sh / h) * z
      cw = sw / s; ch = sh / s
      if (cw > w) cw = w
      if (ch > h) ch = h
      cx = x * (w - cw); cy = y * (h - ch)
      cw = r(cw); ch = r(ch); cx = r(cx); cy = r(cy)
      if (cw < 1) cw = 1
      if (ch < 1) ch = 1
      if (cx + cw > w) cx = w - cw
      if (cy + ch > h) cy = h - ch
      if (m == "fit") {
        fw = r(cw * s); fh = r(ch * s)
        if (fw > sw) fw = sw
        if (fh > sh) fh = sh
        printf "fit %d %d %d %d %d %d\n", cw, ch, cx, cy, fw, fh
      } else printf "fill %d %d %d %d\n", cw, ch, cx, cy
    }'
}

make() { # SRC OUT WxH MODE X Y ZOOM
  local src="$1" out="$2" sz="$3" sw sh w h g
  sw=${sz%x*} sh=${sz#*x}
  read -r w h < <(dims "$src") || return 1
  [ -n "${h:-}" ] || return 1
  read -r -a g < <(geometry "$w" "$h" "$sw" "$sh" "$4" "$5" "$6" "$7")
  mkdir -p "$(dirname "$out")"
  # Near-lossless JPEG at screen size (Lanczos, quality 97, full colour
  # resolution): keeps fine grain, about 2 MB, still quick to decode. The
  # cut is made on the original, so it is resized only once.
  if [ "${g[0]}" = fit ]; then
    # the whole picture over a dimmed, blurred copy of itself (blurred
    # small, then enlarged: same look, a fraction of the time)
    nice -n 19 magick "${src}[0]" -auto-orient \
      \( +clone -filter Triangle -resize "$((sw / 8))x$((sh / 8))^" -gravity center -extent "$((sw / 8))x$((sh / 8))" \
      -blur 0x6 -filter Triangle -resize "${sw}x${sh}!" -modulate 70,90 \) \
      \( -clone 0 -crop "${g[1]}x${g[2]}+${g[3]}+${g[4]}" +repage -filter Lanczos -resize "${g[5]}x${g[6]}!" \) \
      -delete 0 -gravity center -compose over -composite \
      -strip -quality 97 -sampling-factor 4:4:4 "$out.tmp.jpg" &&
      mv -f "$out.tmp.jpg" "$out"
  else
    nice -n 19 magick "${src}[0]" -auto-orient -crop "${g[1]}x${g[2]}+${g[3]}+${g[4]}" +repage \
      -filter Lanczos -resize "${sw}x${sh}!" \
      -strip -quality 97 -sampling-factor 4:4:4 "$out.tmp.jpg" &&
      mv -f "$out.tmp.jpg" "$out"
  fi
}

case "${1:-}" in
  get)
    f="${2:?file}"
    sz=$(size)
    if ! scalable "$f"; then
      echo "$f"
      exit 0
    fi
    # a video's poster is framed like its video (forge-wallapply), so the
    # switch from one to the other does not move the picture
    fr=$(adjust_of "$(readlink -f "${FORGE_WALL_ADJUST_FOR:-$f}")")
    out=$(target "$f" "$sz" "$fr")
    if [ -s "$out" ]; then
      echo "$out"
    elif is_default "$fr"; then
      echo "$f"
      # shellcheck disable=SC2086
      (make "$f" "$out" "$sz" $fr >/dev/null 2>&1 &)
    else
      # framed by hand: shown as framed the first time too (about a second)
      # shellcheck disable=SC2086
      if make "$f" "$out" "$sz" $fr >/dev/null 2>&1; then echo "$out"; else echo "$f"; fi
    fi
    ;;
  all)
    sz=$(size)
    mkdir -p "$cache"
    keep=$(mktemp)
    while IFS= read -r -d '' f; do
      scalable "$f" || continue
      fr=$(adjust_of "$(readlink -f "$f")")
      out=$(target "$f" "$sz" "$fr")
      echo "$out" >>"$keep"
      # shellcheck disable=SC2086
      [ -s "$out" ] || make "$f" "$out" "$sz" $fr
    done < <(find -L "$root" -type f -not -path '*-animated/*' -print0)
    # Copies of pictures that are gone or changed (or framed otherwise).
    find "$cache" -type f | grep -vxFf "$keep" | xargs -r rm -f
    rm -f "$keep"
    ;;
  adjust)
    adjust_of "$(readlink -f "${2:?file}")"
    ;;
  frame)
    [ $# -ge 4 ] || { echo "usage: forge-wallscale frame SRC OUT WxH [MODE X Y ZOOM]" >&2; exit 2; }
    fr=$(FORGE_WALL_ADJUST=/dev/null adjust_of "")
    [ $# -ge 8 ] && fr="$5 $6 $7 $8"
    # shellcheck disable=SC2086
    make "$2" "$3" "$4" $fr
    ;;
  geometry)
    shift
    geometry "$@"
    ;;
  *)
    echo "usage: forge-wallscale get FILE | all | adjust FILE | frame SRC OUT WxH [MODE X Y ZOOM]" >&2
    exit 2
    ;;
esac
