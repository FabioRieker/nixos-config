# forge-wallapply: put a wallpaper on screen, still or animated.
#
#   forge-wallapply FILE        a picture, or a video (mp4, webm, mkv, mov)
#   forge-wallapply --restore   start the animated wallpaper again after login
#   forge-wallapply --stop      end the animated wallpaper (a still was set)
#
# Pictures go through HyDE (transition and colours in one step). A video
# shows its poster first (NAME.jpg next to it, or its first frame): the
# poster gives the colours and the transition, then the video plays over it
# with mpvpaper, looping, muted and hardware decoded. It pauses while a window
# is fullscreen (wallpaper.toml: pause_fullscreen) and in game mode.

set -u
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/forge"
state="$state_dir/wall-animated"
conf="${XDG_CONFIG_HOME:-$HOME/.config}/forge/wallpaper.toml"
wenv="${XDG_CONFIG_HOME:-$HOME/.config}/forge/wallpaper.env"
mkdir -p "$state_dir"

get() { sed -n "s/^$1[[:space:]]*=[[:space:]]*\"\{0,1\}\([^\"#[:space:]]*\).*/\1/p" "$conf" 2>/dev/null | head -1; }

# The running players. Nix wraps mpvpaper, so its process name is not
# "mpvpaper" (pkill -x never matched and every video stayed on screen, on top
# of any still set later): match the program path instead.
players() { pgrep -u "$(id -u)" -f '/bin/mpvpaper( |$)'; }

stop_videos() { # [pid to keep]
  local p
  for p in $(players); do [ "$p" = "${1:-}" ] || kill "$p" 2>/dev/null; done
}

start_video() { # video
  local mon opts pid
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
  opts=(-l background -o "no-audio loop hwdec=auto-safe $(frame_opts "$1" "$mon") keepaspect=yes video-sync=display-resample")
  [ "$(get pause_fullscreen)" != false ] && opts=(-p -a FULL "${opts[@]}")
  # in a scope of its own: started from a service (login, a rebuild) it
  # would otherwise end with that service
  setsid systemd-run --user --scope --collect --quiet -- \
    mpvpaper "${opts[@]}" "$mon" "$1" >/dev/null 2>&1 </dev/null 9>&- &
  pid=$!
  printf '%s\n' "$1" >"$state"
  # the old video goes once the new one has its surface: no gap between them
  for _ in $(seq 60); do
    hyprctl -j layers | jq -e --argjson p "$pid" '[.. | objects | select(.pid? == $p)] | length > 0' >/dev/null && break
    sleep 0.05
  done
  stop_videos "$pid"
}

# mpv options that frame a video like forge-wallscale frames a picture
# (forge-wallscale adjust: MODE X Y ZOOM). panscan=1 fills the screen;
# video-pan moves the picture by a share of its own size, so the part that
# does not fit is worked out from the video and screen sizes.
frame_opts() { # video monitor
  local fr vw vh sw sh
  read -r -a fr < <(forge-wallscale adjust "$1")
  [ "${fr[*]}" = "fill 0.500 0.500 1.000" ] && { echo "panscan=1.0"; return; }
  IFS=, read -r vw vh < <(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$1" | head -1)
  read -r sw sh < <(hyprctl -j monitors | jq -r --arg m "$2" '.[] | select(.name == $m) | "\(.width) \(.height)"')
  awk -v m="${fr[0]}" -v x="${fr[1]}" -v y="${fr[2]}" -v z="${fr[3]}" -v vw="${vw:-0}" -v vh="${vh:-0}" -v sw="${sw:-0}" -v sh="${sh:-0}" 'BEGIN {
    if (vw <= 0 || vh <= 0 || sw <= 0 || sh <= 0) { print "panscan=1.0"; exit }
    if (m == "fit") s = (sw / vw < sh / vh ? sw / vw : sh / vh) * z
    else s = (sw / vw > sh / vh ? sw / vw : sh / vh) * z
    w = vw * s; h = vh * s
    px = (w > sw) ? (0.5 - x) * (w - sw) / w : 0
    py = (h > sh) ? (0.5 - y) * (h - sh) / h : 0
    printf "panscan=%s video-zoom=%.4f video-pan-x=%.4f video-pan-y=%.4f\n", (m == "fit" ? "0.0" : "1.0"), log(z) / log(2), px, py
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
  *.mp4 | *.webm | *.mkv | *.mov)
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
