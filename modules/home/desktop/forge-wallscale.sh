#!/usr/bin/env bash
# Wallpapers cut to the screen size, so awww never resizes a large picture
# while it draws a transition (the library has 4K to 8K images).
#
#   forge-wallscale get FILE    print the screen-sized copy of FILE, or FILE
#                               itself if there is none yet (one is made in
#                               the background for next time)
#   forge-wallscale all         make the missing copies for the whole library
#   forge-wallscale adjust FILE print FILE's settings: MODE X Y ZOOM BRIGHT
#                               CONTRAST SAT BLUR TINT AMOUNT SPEED
#   forge-wallscale frame SRC OUT WxH [MODE X Y ZOOM [BRIGHT CONTRAST SAT BLUR TINT AMOUNT]]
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
# and its look (the same for a video, through mpv: forge-wallapply):
#   bright, contrast, sat   -100 to 100, 0 unchanged (sat -100: grey)
#   blur                    0 to 100 (0.3 screen pixels of radius each)
#   tint, amount            a colour (rrggbb) laid over it, 0 to 100 %
#   speed                   videos only, 0.25 to 2
# Keys it does not know are kept.
set -u
# decimal points whatever the language
export LC_NUMERIC=C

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
    b = 0; c = 0; s = 0; bl = 0; t = "none"; a = 0; sp = 1
    n = split(l, f, " ")
    for (i = 1; i <= n; i++) {
      k = f[i]; sub(/=.*/, "", k); v = f[i]; sub(/^[^=]*=/, "", v)
      # (v + 0: compared as a number, not as text)
      num = (v ~ /^[0-9]*\.?[0-9]+$/)
      int_ = (v ~ /^-?[0-9]+$/)
      if (k == "mode" && (v == "fill" || v == "fit")) m = v
      else if (k == "x" && num && v + 0 <= 1) x = v + 0
      else if (k == "y" && num && v + 0 <= 1) y = v + 0
      else if (k == "zoom" && num && v + 0 >= 1 && v + 0 <= 8) z = v + 0
      else if (k == "bright" && int_ && v + 0 >= -100 && v + 0 <= 100) b = v + 0
      else if (k == "contrast" && int_ && v + 0 >= -100 && v + 0 <= 100) c = v + 0
      else if (k == "sat" && int_ && v + 0 >= -100 && v + 0 <= 100) s = v + 0
      else if (k == "blur" && int_ && v + 0 >= 0 && v + 0 <= 100) bl = v + 0
      else if (k == "tint" && v ~ /^[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]$/) t = tolower(v)
      else if (k == "amount" && int_ && v + 0 >= 0 && v + 0 <= 100) a = v + 0
      else if (k == "speed" && num && v + 0 >= 0.25 && v + 0 <= 2) sp = v + 0
    }
    if (t == "none") a = 0
    if (a == 0) t = "none"
    printf "%s %.3f %.3f %.3f %d %d %d %d %s %d %.2f\n", m, x, y, z, b, c, s, bl, t, a, sp
  }'
}

# What a picture's copy depends on: everything but the speed.
still() { echo "${1% *}"; }
is_default() { [ "$(still "$1")" = "fill 0.500 0.500 1.000 0 0 0 0 none 0" ]; }

target() { # FILE SIZE FRAMING
  local key
  # keyed by the real file, so a link to it (Favorites) shares its copy
  key=$(stat -Lc '%n|%s|%Y' "$(readlink -f "$1")" | md5sum | cut -c1-16)
  if is_default "$3"; then
    echo "$cache/$key-$2-q97.jpg"
  else
    echo "$cache/$key-$2-$(still "$3" | md5sum | cut -c1-8)-q97.jpg"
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

# ImageMagick steps for the look, in the order mpv applies them to a video:
# brightness, contrast and saturation, then blur, then the tint.
look() { # WxH BRIGHT CONTRAST SAT BLUR TINT AMOUNT
  local sw=${1%x*} sh=${1#*x}
  [ "$2" != 0 ] || [ "$3" != 0 ] && printf '%s\n' -brightness-contrast "$2x$3"
  [ "$4" != 0 ] && printf '%s\n' -modulate "100,$((100 + $4))"
  # blurred at a quarter of the size, like the video shader
  [ "$5" != 0 ] && printf '%s\n' -filter Triangle -resize 25% -blur "0x$(awk -v b="$5" 'BEGIN { printf "%.3f", b * 0.3 / 4 }')" \
    -filter Triangle -resize "${sw}x${sh}!"
  [ "$7" != 0 ] && [ "$6" != none ] && printf '%s\n' -fill "#$6" -colorize "$7"
  return 0
}

make() { # SRC OUT WxH MODE X Y ZOOM [BRIGHT CONTRAST SAT BLUR TINT AMOUNT]
  local src="$1" out="$2" sz="$3" sw sh w h g fx
  sw=${sz%x*} sh=${sz#*x}
  read -r w h < <(dims "$src") || return 1
  [ -n "${h:-}" ] || return 1
  read -r -a g < <(geometry "$w" "$h" "$sw" "$sh" "$4" "$5" "$6" "$7")
  mapfile -t fx < <(look "$sz" "${8:-0}" "${9:-0}" "${10:-0}" "${11:-0}" "${12:-none}" "${13:-0}")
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
      -delete 0 -gravity center -compose over -composite "${fx[@]}" -type TrueColor \
      -strip -quality 97 -sampling-factor 4:4:4 "$out.tmp.jpg" &&
      mv -f "$out.tmp.jpg" "$out"
  else
    nice -n 19 magick "${src}[0]" -auto-orient -crop "${g[1]}x${g[2]}+${g[3]}+${g[4]}" +repage \
      -filter Lanczos -resize "${sw}x${sh}!" "${fx[@]}" -type TrueColor \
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
      # shellcheck disable=SC2046
      (make "$f" "$out" "$sz" $(still "$fr") >/dev/null 2>&1 &)
    else
      # framed by hand: shown as framed the first time too (about a second)
      # shellcheck disable=SC2046
      if make "$f" "$out" "$sz" $(still "$fr") >/dev/null 2>&1; then echo "$out"; else echo "$f"; fi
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
      # shellcheck disable=SC2046
      [ -s "$out" ] || make "$f" "$out" "$sz" $(still "$fr")
    done < <(find -L "$root" -type f -not -path '*-animated/*' -print0)
    # Copies of pictures that are gone or changed (or framed otherwise).
    find "$cache" -type f | grep -vxFf "$keep" | xargs -r rm -f
    rm -f "$keep"
    ;;
  adjust)
    adjust_of "$(readlink -f "${2:?file}")"
    ;;
  frame)
    [ $# -ge 4 ] || { echo "usage: forge-wallscale frame SRC OUT WxH [MODE X Y ZOOM [BRIGHT CONTRAST SAT BLUR TINT AMOUNT]]" >&2; exit 2; }
    src="$2" out="$3" sz="$4"
    shift 4
    # shellcheck disable=SC2046
    [ $# -ge 4 ] || set -- $(still "$(FORGE_WALL_ADJUST=/dev/null adjust_of "")")
    make "$src" "$out" "$sz" "$@"
    ;;
  geometry)
    shift
    geometry "$@"
    ;;
  *)
    echo "usage: forge-wallscale get FILE | all | adjust FILE | frame SRC OUT WxH [MODE X Y ZOOM [LOOK...]]" >&2
    exit 2
    ;;
esac
