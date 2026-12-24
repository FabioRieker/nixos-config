# forge-wallapply: put a wallpaper on screen, still or animated.
#
#   forge-wallapply FILE        a picture, or a video (mp4, webm, mkv, mov)
#   forge-wallapply --restore   start the animated wallpaper again after login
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

start_video() { # video
  local mon opts
  mon=$(hyprctl -j monitors | jq -r '([.[] | select(.focused)][0] // .[0]).name')
  opts=(-l background -o "no-audio loop hwdec=auto-safe panscan=1.0 keepaspect=yes video-sync=display-resample")
  [ "$(get pause_fullscreen)" != false ] && opts=(-p -a FULL "${opts[@]}")
  pkill -x mpvpaper 2>/dev/null
  setsid mpvpaper "${opts[@]}" "$mon" "$1" >/dev/null 2>&1 </dev/null &
  printf '%s\n' "$1" >"$state"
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
    FORGE_WALL_POSTER=1 hyde-shell wallpaper.sh -G -s "$poster" &
    dur=0.9
    # shellcheck disable=SC1090
    [ -f "$wenv" ] && . "$wenv" && dur=${wallTransDuration:-$dur}
    sleep "$(awk -v d="$dur" 'BEGIN { print d + 0.1 }')"
    start_video "$f"
    wait
    ;;
  *)
    # the old video gives way to its poster, which then fades to the new
    # picture (HyDE's wallpaper step stops the video)
    exec hyde-shell wallpaper.sh -G -s "$f"
    ;;
esac
