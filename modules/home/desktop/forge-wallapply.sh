# forge-wallapply: put a wallpaper on screen, still or animated.
#
#   forge-wallapply FILE        a picture, a video (mp4, webm, mkv, mov) or an
#                               ASCII wallpaper (.ascii, forge-screensaver walls)
#   forge-wallapply --restore   start the animated wallpaper again after login
#   forge-wallapply --stop      end the animated wallpaper (a still was set)
#   forge-wallapply --options FILE  the mpv options FILE would play with
#
# Pictures go through HyDE (transition and colours in one step). A video
# shows its poster first (NAME.jpg next to it, or its first frame): the
# poster gives the colours and the transition, then the video plays over it
# with mpvpaper, looping, muted and hardware decoded. It pauses while a window
# is fullscreen (wallpaper.toml: pause_fullscreen, mpvpaper itself) and, through
# forge-wallpause, with a game, the lock screen or windows covering it.
# An ASCII wallpaper is the same with forge-layer-run drawing one of the
# screensaver's scenes live instead of mpvpaper (wallpaper.toml: ascii_fps,
# 20 by default; its look settings: brightness, contrast, saturation, tint
# and speed).

set -u
export LC_NUMERIC=C
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/forge"
state="$state_dir/wall-animated"
conf="${XDG_CONFIG_HOME:-$HOME/.config}/forge/wallpaper.toml"
wenv="${XDG_CONFIG_HOME:-$HOME/.config}/forge/wallpaper.env"
mkdir -p "$state_dir"

get() { sed -n "s/^$1[[:space:]]*=[[:space:]]*\"\{0,1\}\([^\"#[:space:]]*\).*/\1/p" "$conf" 2>/dev/null | head -1; }

# The running players. Nix wraps mpvpaper, so its process name is not
# "mpvpaper" (pkill -x never matched and every video stayed on screen, on top
# of any still set later): match the program path instead.
players() { pgrep -u "$(id -u)" -f '/bin/mpvpaper( |$)|forge-layer-run wall '; }

stop_videos() { # [pid to keep]
  local p
  for p in $(players); do [ "$p" = "${1:-}" ] || kill "$p" 2>/dev/null; done
}

start_video() { # video
  local mon opts pid ipc
  # one change at a time (a screen coming back can fire several restores)
  exec 9>"$state_dir/video.lock"
  flock 9
  # the main screen (pinned at 0x0), not whichever has focus; nothing while
  # only Hyprland's placeholder output exists (screen off): the video starts
  # again when a screen comes back (monitor.added runs --restore)
  mon=$(hyprctl -j monitors | jq -r '([.[] | select(.name != "FALLBACK" and .x == 0 and .y == 0)][0] // [.[] | select(.name != "FALLBACK" and .focused)][0] // {name: ""}).name')
  if [ -z "$mon" ]; then
    stop_videos
    printf '%s\n' "$1" >"$state"
    return 0
  fi
  # its socket is named once per start (the old player removes its own as
  # it goes); the picker finds it through wallanim-ipc
  ipc="${XDG_RUNTIME_DIR:-/tmp}/forge/wallanim-$(date +%s%N).sock"
  mkdir -p "${ipc%/*}"
  if [[ "${1,,}" == *.ascii ]]; then
    # in a scope of its own, like mpvpaper below
    setsid systemd-run --user --scope --collect --quiet -- \
      forge-layer-run wall $(ascii_opts "$1") --output "$mon" >/dev/null 2>&1 </dev/null 9>&- &
    pid=$!
  else
  opts=(-l background -o "no-audio loop $(video_opts "$1" "$mon" "$ipc") keepaspect=yes video-sync=display-resample")
  [ "$(get pause_fullscreen)" != false ] && opts=(-p -a FULL "${opts[@]}")
  # in a scope of its own: started from a service (login, a rebuild) it
  # would otherwise end with that service
  setsid systemd-run --user --scope --collect --quiet -- \
    mpvpaper "${opts[@]}" "$mon" "$1" >/dev/null 2>&1 </dev/null 9>&- &
  pid=$!
  fi
  printf '%s\n' "$1" >"$state"
  printf '%s\n' "$ipc" >"${ipc%/*}/wallanim-ipc"
  # the old video goes once the new one has its surface: no gap between them
  for _ in $(seq 60); do
    hyprctl -j layers | jq -e --argjson p "$pid" '[.. | objects | select(.pid? == $p)] | length > 0' >/dev/null && break
    sleep 0.05
  done
  stop_videos "$pid"
  # paused straight away if a game, the lock screen or windows hide it
  forge-wallpause check 2>/dev/null
}

# mpv options for a video: framed and looking like forge-wallscale makes a
# picture (forge-wallscale adjust: MODE X Y ZOOM BRIGHT CONTRAST SAT BLUR
# TINT AMOUNT SPEED), with the frame rate and decoding from wallpaper.toml.
# panscan=1 fills the screen; video-pan moves the picture by a share of its
# own size. Brightness, contrast and saturation are mpv's own equaliser;
# blur and tint a small shader. All of it runs on the GPU: measured on a
# 3440x1440 video, ~5 % of one CPU core and no measurable GPU load, with or
# without them (software decoding instead: ~60 %).
video_opts() { # video monitor [ipc socket]
  local a vw vh sw sh o fps sh_dir sh_file
  read -r -a a < <(forge-wallscale adjust "$1")
  o="panscan=1.0"
  if [ "${a[0]} ${a[1]} ${a[2]} ${a[3]}" != "fill 0.500 0.500 1.000" ]; then
    IFS=, read -r vw vh < <(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$1" | head -1)
    read -r sw sh < <(hyprctl -j monitors | jq -r --arg m "$2" '.[] | select(.name == $m) | "\(.width) \(.height)"')
    o=$(awk -v m="${a[0]}" -v x="${a[1]}" -v y="${a[2]}" -v z="${a[3]}" -v vw="${vw:-0}" -v vh="${vh:-0}" -v sw="${sw:-0}" -v sh="${sh:-0}" 'BEGIN {
      if (vw <= 0 || vh <= 0 || sw <= 0 || sh <= 0) { print "panscan=1.0"; exit }
      if (m == "fit") s = (sw / vw < sh / vh ? sw / vw : sh / vh) * z
      else s = (sw / vw > sh / vh ? sw / vw : sh / vh) * z
      w = vw * s; h = vh * s
      px = (w > sw) ? (0.5 - x) * (w - sw) / w : 0
      py = (h > sh) ? (0.5 - y) * (h - sh) / h : 0
      printf "panscan=%s video-zoom=%.4f video-pan-x=%.4f video-pan-y=%.4f\n", (m == "fit" ? "0.0" : "1.0"), log(z) / log(2), px, py
    }')
  fi
  [ "${a[4]}" != 0 ] && o+=" brightness=${a[4]}"
  [ "${a[5]}" != 0 ] && o+=" contrast=${a[5]}"
  [ "${a[6]}" != 0 ] && o+=" saturation=${a[6]}"
  [ "${a[10]}" != 1.00 ] && o+=" speed=${a[10]}"
  if [ "${a[7]}" != 0 ] || [ "${a[9]}" != 0 ]; then
    sh_dir="${XDG_CACHE_HOME:-$HOME/.cache}/forge/wallshaders"
    mkdir -p "$sh_dir"
    sh_file="$sh_dir/$(printf '%s' "${a[7]} ${a[8]} ${a[9]}" | md5sum | cut -c1-12).glsl"
    [ -s "$sh_file" ] || shader "$(awk -v b="${a[7]}" 'BEGIN { print b * 0.3 }')" "${a[8]}" "${a[9]}" >"$sh_file"
    o+=" glsl-shaders=$sh_file"
  fi
  # performance (wallpaper settings)
  fps=$(get anim_fps)
  case "$fps" in 15 | 24 | 30 | 60) o+=" vf=fps=$fps" ;; esac
  if [ "$(get anim_hwdec)" = false ]; then o+=" hwdec=no"; else o+=" hwdec=auto-safe"; fi
  # the picker asks the player how it decodes
  [ -n "${3:-}" ] && o+=" input-ipc-server=$3"
  echo "$o"
}

# forge-layer-run options for an ASCII wallpaper: its scene and lettering
# (the .ascii file), the frame rate (ascii_fps) and its look settings.
ascii_opts() { # file.ascii
  local a e l fps logo
  e=$(sed -n 's/^effect=\([a-z]*\).*/\1/p' "$1" | head -1)
  l=$(sed -n 's/^lettering=\([a-z]*\).*/\1/p' "$1" | head -1)
  read -r -a a < <(forge-wallscale adjust "$1")
  fps=$(get ascii_fps)
  case "$fps" in 10 | 15 | 20 | 30) ;; *) fps=20 ;; esac
  logo=$(cat "${XDG_STATE_HOME:-$HOME/.local/state}/forge/screensaver-logo" 2>/dev/null)
  echo "--effect ${e:-aurora} --lettering ${l:-none} --logo ${logo:-elegidos} --fps $fps --speed ${a[10]:-1} --look ${a[4]:-0},${a[5]:-0},${a[6]:-0},${a[8]:-none},${a[9]:-0}"
}

# An mpv shader: a gaussian blur of SIGMA screen pixels (worked at a quarter
# of the size, as forge-wallscale blurs a picture) and a TINT colour laid
# over at AMOUNT %. Nothing for 0 0.
shader() { # SIGMA TINT AMOUNT
  awk -v sig="$1" -v tint="$2" -v amt="$3" '
  function hex(h,   i, v) { v = 0; h = tolower(h); for (i = 1; i <= 2; i++) v = v * 16 + index("0123456789abcdef", substr(h, i, 1)) - 1; return v }
  BEGIN {
    if (sig > 0) {
      s = sig / 4; n = int(3 * s + 0.999); if (n > 24) n = 24; if (n < 1) n = 1
      print "//!HOOK OUTPUT\n//!BIND HOOKED\n//!SAVE FORGEA\n//!WIDTH HOOKED.w 4 /\n//!HEIGHT HOOKED.h 4 /\n//!DESC forge blur down"
      print "vec4 hook() {\n    vec2 d = HOOKED_pt;\n    return 0.25 * (HOOKED_tex(HOOKED_pos - d) + HOOKED_tex(HOOKED_pos + vec2(d.x, -d.y)) + HOOKED_tex(HOOKED_pos + vec2(-d.x, d.y)) + HOOKED_tex(HOOKED_pos + d));\n}\n"
      for (p = 0; p < 2; p++) {
        src = p ? "FORGEB" : "FORGEA"; dst = p ? "FORGEA" : "FORGEB"
        printf "//!HOOK OUTPUT\n//!BIND %s\n//!SAVE %s\n//!WIDTH %s.w\n//!HEIGHT %s.h\n//!DESC forge blur %s\n", src, dst, src, src, p ? "y" : "x"
        printf "vec4 hook() {\n    vec4 acc = vec4(0.0);\n    float wsum = 0.0;\n    for (int i = -%d; i <= %d; i++) {\n        float w = exp(-float(i * i) / %.4f);\n        acc += w * %s_tex(%s_pos + float(i) * %s * %s_pt);\n        wsum += w;\n    }\n    return acc / wsum;\n}\n\n", n, n, 2 * s * s, src, src, p ? "vec2(0.0, 1.0)" : "vec2(1.0, 0.0)", src
      }
      print "//!HOOK OUTPUT\n//!BIND HOOKED\n//!BIND FORGEA\n//!DESC forge blur up\nvec4 hook() {\n    return FORGEA_tex(HOOKED_pos);\n}\n"
    }
    if (amt > 0 && tint ~ /^[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]$/)
      printf "//!HOOK OUTPUT\n//!BIND HOOKED\n//!DESC forge tint\nvec4 hook() {\n    vec4 c = HOOKED_tex(HOOKED_pos);\n    c.rgb = mix(c.rgb, vec3(%.4f, %.4f, %.4f), %.4f);\n    return c;\n}\n", hex(substr(tint, 1, 2)) / 255, hex(substr(tint, 3, 2)) / 255, hex(substr(tint, 5, 2)) / 255, amt / 100
  }'
}

poster_of() { # video -> picture for the colours and the first frame
  local p="${1%.*}.jpg" cache
  [ -f "$p" ] && { printf '%s\n' "$p"; return; }
  cache="${XDG_CACHE_HOME:-$HOME/.cache}/forge/posters"
  mkdir -p "$cache"
  p="$cache/$(printf '%s' "$1" | md5sum | cut -c1-16).jpg"
  [ -s "$p" ] || ffmpeg -nostdin -v error -y -i "$1" -frames:v 1 -q:v 3 "$p" || return 1
  printf '%s\n' "$p"
}

if [ "${1:-}" = --stop ]; then
  stop_videos
  rm -f "$state"
  exit 0
fi

# the mpv options a video would get on the main screen (to check them)
if [ "${1:-}" = --options ]; then
  f=$(readlink -f "${2:?video}") || exit 1
  mon=$(hyprctl -j monitors 2>/dev/null | jq -r '([.[] | select(.name != "FALLBACK" and .x == 0 and .y == 0)][0] // {name: ""}).name' 2>/dev/null)
  video_opts "$f" "$mon"
  exit 0
fi

if [ "${1:-}" = --restore ]; then
  [ -s "$state" ] || exit 0
  v=$(cat "$state")
  [ -f "$v" ] && start_video "$v"
  exit 0
fi

[ $# -ge 1 ] || { echo "usage: forge-wallapply FILE | --restore" >&2; exit 2; }
f=$(readlink -f "$1") || exit 1
[ -f "$f" ] || { echo "forge-wallapply: no such file: $1" >&2; exit 1; }

case "${f,,}" in
  *.mp4 | *.webm | *.mkv | *.mov | *.ascii)
    poster=$(poster_of "$f") || exit 1
    # the poster fades in with the usual transition; the video starts once it
    # has landed, so the switch from poster to moving picture is seamless
    FORGE_WALL_POSTER=1 FORGE_WALL_ADJUST_FOR="$f" hyde-shell wallpaper.sh -G -s "$poster" &
    hyde=$!
    dur=0.7
    # shellcheck disable=SC1090
    [ -f "$wenv" ] && . "$wenv" && dur=${wallTransDuration:-$dur}
    sleep "$(awk -v d="$dur" 'BEGIN { print d + 0.1 }')"
    start_video "$f"
    # only the colour step: a bare wait would wait for the player forever
    wait "$hyde"
    ;;
  *)
    # the old video gives way to its poster, which then fades to the new
    # picture (HyDE's wallpaper step stops the video)
    exec hyde-shell wallpaper.sh -G -s "$f"
    ;;
esac
