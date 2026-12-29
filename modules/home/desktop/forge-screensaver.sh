#!/usr/bin/env bash
# forge-screensaver: the animated screensaver (see pkgs/forge-screensaver).
# The logo and the time take turns on a dark screen, each told by one of
# thirteen small scenes picked at random; any key, mouse movement or click
# ends it.
#
#   forge-screensaver               start it, unless switched off or something
#                                   is on screen (hypridle runs this when idle)
#   forge-screensaver force         start it whatever is on screen
#   forge-screensaver test [EFFECT] start it now with one effect (or random)
#   forge-screensaver list          the effects
#   forge-screensaver logos         the logos
#   forge-screensaver logo [NAME]   show or choose the logo: one name, several
#                                   separated by commas (they take turns),
#                                   "elegidos" (the default: the eleven drawn
#                                   from fonts, in turn) or "aleatorio" (all)
#   forge-screensaver off|on|toggle start it when idle, or not
#   forge-screensaver status        on or off
#   forge-screensaver why           what keeps it from starting now
#   forge-screensaver stop          close it
#   forge-screensaver intro [on|off] the login intro: a logo forms for two
#                                   seconds as the session starts (on by
#                                   default; with no argument: play it now)
#   forge-screensaver walls [--missing]  (re)make the ASCII wallpapers for
#                                   the wallpaper picker (category "ASCII");
#                                   --missing: only if this version's are not
#                                   there yet (at login)
#
# Settings in ~/.config/forge/screensaver.toml (all optional):
#   logo = "elegidos"   see `forge-screensaver logos` (`logo NAME` wins)
#   fps = 60
#   font_size = 13
#
# It does not start while game mode is on, a game or a fullscreen window
# is showing, or the screen is locked; idle inhibitors (a playing video)
# already hold hypridle back. While it runs the animated wallpaper is paused
# (forge-wallpause) and the mouse pointer is hidden.
set -u

dir="${XDG_RUNTIME_DIR:-/tmp}/forge"
state="${XDG_STATE_HOME:-$HOME/.local/state}/forge"
off_file="$state/screensaver-off"
logo_file="$state/screensaver-logo"
conf="${XDG_CONFIG_HOME:-$HOME/.config}/forge/screensaver.toml"
flag="$dir/screensaver"
mkdir -p "$dir" "$state"

get() { sed -n "s/^$1[[:space:]]*=[[:space:]]*\"\{0,1\}\([^\"#[:space:]]*\).*/\1/p" "$conf" 2>/dev/null | head -1; }

# The running windows, one pid file per screen.
pids() {
  local f p
  for f in "$dir"/screensaver.*.pid; do
    [ -e "$f" ] || continue
    p=$(cat "$f" 2>/dev/null)
    if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then echo "$p"; else rm -f "$f"; fi
  done
}

why() {
  [ -e "$off_file" ] && echo off
  [ -e "$dir/gamemode" ] && echo gamemode
  pgrep -u "$(id -u)" -f '/bin/hyprlock( |$)|hyprlock-wrapped|forge-lock-run' >/dev/null && echo locked
  local clients ws
  clients=$(hyprctl -j clients 2>/dev/null) || clients='[]'
  ws=$(hyprctl -j monitors 2>/dev/null | jq -c '[.[].activeWorkspace.id]' 2>/dev/null) || ws='[]'
  [ -n "$ws" ] || ws='[]'
  jq -e 'any(.[]; (.class // "") | test("^steam_app_[0-9]+$|^gamescope$"))' <<<"$clients" >/dev/null 2>&1 && echo game
  jq -e --argjson ws "$ws" 'any(.[]; .mapped and ((.fullscreen // 0) != 0) and (.class != "forge.screensaver") and (.workspace.id as $w | $ws | index($w)))' <<<"$clients" >/dev/null 2>&1 && echo fullscreen
  [ -n "$(pids)" ] && echo running
}

restore() {
  hyprctl eval 'hl.config({ cursor = { invisible = false } })' >/dev/null 2>&1
  rm -f "$flag"
  forge-wallpause check 2>/dev/null
}

stop() {
  local p n=0
  for p in $(pids); do kill "$p" 2>/dev/null; done
  # one that does not answer within a second is ended outright
  while [ -n "$(pids)" ] && [ "$n" -lt 10 ]; do
    sleep 0.1
    n=$((n + 1))
  done
  for p in $(pids); do kill -9 "$p" 2>/dev/null; done
}

# Close every window once one of them ends, or once the screen locks.
watch() {
  exec 9>"$dir/screensaver.watch"
  flock -n 9 || return 0
  sleep 1.5
  local n0 n
  n0=$(pids | wc -l)
  while :; do
    n=$(pids | wc -l)
    if [ "$n" -lt "$n0" ] || [ "$n" -eq 0 ] || pgrep -u "$(id -u)" -f '/bin/hyprlock( |$)|hyprlock-wrapped|forge-lock-run' >/dev/null; then
      stop
      break
    fi
    sleep 0.3
  done
  sleep 0.2
  restore
}

start() { # EFFECT
  [ -z "$(pids)" ] || return 0
  local effect=${1:-random} logo fps size bg mons m q
  logo=$(cat "$logo_file" 2>/dev/null || get logo)
  fps=$(get fps)
  size=$(get font_size)
  bg=$(sed -n 's/^background[[:space:]]*#\{0,1\}\([0-9A-Fa-f]\{6\}\).*/\1/p' "${XDG_CONFIG_HOME:-$HOME/.config}/kitty/theme.conf" 2>/dev/null | head -1)
  mons=$(hyprctl -j monitors 2>/dev/null | jq -r '.[] | select(.name != "FALLBACK" and (.disabled | not) and .dpmsStatus) | .name')
  [ -n "$mons" ] || return 0
  touch "$flag"
  forge-wallpause check 2>/dev/null
  hyprctl eval 'hl.config({ cursor = { invisible = true } })' >/dev/null 2>&1
  for m in $mons; do
    q="kitty --config NONE --class forge.screensaver --title Screensaver"
    q+=" -o font_family='CaskaydiaCove Nerd Font Mono' -o font_size=${size:-13}"
    q+=" -o window_padding_width=0 -o background=#${bg:-05070c} -o background_opacity=1"
    q+=" -o confirm_os_window_close=0 -o enable_audio_bell=no -o shell_integration=disabled"
    q+=" -o allow_remote_control=no -o mouse_hide_wait=0 -o sync_to_monitor=yes -o repaint_delay=6 -o input_delay=1"
    q+=" -e forge-screensaver-run --effect $effect --logo ${logo:-elegidos} --fps ${fps:-60} --pidfile $dir/screensaver.$m.pid"
    hyprctl dispatch "hl.dsp.exec_cmd(\"$q\", { monitor = \"$m\" })" >/dev/null
  done
  # the watcher outlives this script (hypridle does not wait for it)
  setsid -f "$0" __watch >/dev/null 2>&1 </dev/null
}

# --- the login intro -------------------------------------------------------
# Never in the way: it draws on top for ~2.5 s without taking the keyboard
# or the mouse, ends by itself (and is killed after 6 s), and is skipped
# when turned off, right after another login (under a minute), or when a
# game session (gamescope, Steam's big picture) is starting.
intro_off="$state/intro-off"
intro_last="$state/intro-last"
INTRO_EFFECTS="disolver katana fragua aurora bandada sumi"
intro() {
  [ -e "$intro_off" ] && return 0
  local now last
  now=$(date +%s)
  last=$(cat "$intro_last" 2>/dev/null || echo 0)
  echo "$now" >"$intro_last"
  [ $((now - ${last:-0})) -lt 60 ] && return 0
  pgrep -u "$(id -u)" -f '(^|/)gamescope( |$)|steam.*(-gamepadui|-bigpicture|-tenfoot)' >/dev/null && return 0
  local logo e
  logo=$(cat "$logo_file" 2>/dev/null || get logo)
  e=$(printf '%s\n' $INTRO_EFFECTS | shuf -n 1)
  setsid -f timeout 6 forge-layer-run intro --logo "${logo:-elegidos}" --effect "$e" --seconds 2 >/dev/null 2>&1 </dev/null
  return 0
}

# --- ASCII wallpapers --------------------------------------------------------
# One file per wallpaper (NAME.ascii: the scene and what it shows) with a
# poster (NAME.jpg) for the picker's thumbnail and the theme colours;
# forge-wallapply plays it with forge-layer-run. Scenes that read as
# landscapes, each bare, with the logo and with the clock.
WALL_SCENES="aurora dunas agujero neon bonsai marea constelacion"
WALLS_VERSION=1
walls() {
  local out="$HOME/Pictures/Wallpapers-Animated/ASCII" size e l name tmp
  if [ "${1:-}" = --missing ]; then
    [ "$(cat "$out/.version" 2>/dev/null)" = "$WALLS_VERSION" ] && return 0
    exec 7>"$dir/walls.lock"
    flock -n 7 || return 0
  fi
  size=$(hyprctl -j monitors 2>/dev/null | jq -r '([.[] | select(.name != "FALLBACK" and .x == 0 and .y == 0)][0] // {width: 3440, height: 1440}) | "\(.width)x\(.height)"' 2>/dev/null)
  [ -n "$size" ] || size=3440x1440
  mkdir -p "$out"
  for e in $WALL_SCENES; do
    for l in none logo clock; do
      case $l in none) name=${e^} ;; logo) name="${e^}-con-logo" ;; clock) name="${e^}-con-reloj" ;; esac
      printf 'effect=%s\nlettering=%s\n' "$e" "$l" >"$out/$name.ascii"
      tmp="$out/.$name.jpg.tmp.png"
      if forge-screensaver-run record "$tmp" --effect "$e" --lettering "$l" --enter 8 --hold 600 --at 30 \
        --screen "$size" --size "$size" --seed 7 --clock-start 21:47:00 >/dev/null 2>&1; then
        magick "$tmp" -quality 92 "$out/$name.jpg" 2>/dev/null || mv "$tmp" "$out/$name.jpg"
      fi
      rm -f "$tmp"
    done
  done
  echo "$WALLS_VERSION" >"$out/.version"
  printf '%s\n' "These wallpapers are drawn live by the screensaver's scenes (forge-screensaver walls makes them again)." >"$out/SOURCES.txt"
}

case "${1:-start}" in
  start)
    [ -z "$(why)" ] && start random
    ;;
  force) [ -z "$(pids)" ] && start random ;;
  test)
    if [ -n "${2:-}" ] && ! forge-screensaver-run list | grep -q "^$2 "; then
      echo "unknown effect: $2 (forge-screensaver list)" >&2
      exit 2
    fi
    stop
    sleep 0.3
    start "${2:-random}"
    ;;
  list) forge-screensaver-run list ;;
  logos) forge-screensaver-run logos ;;
  logo)
    if [ -z "${2:-}" ]; then
      l=$(cat "$logo_file" 2>/dev/null || get logo)
      echo "${l:-elegidos}"
    elif [ "$2" = aleatorio ] || [ "$2" = random ] || [ "$2" = elegidos ]; then
      echo "$2" >"$logo_file"
    else
      for n in ${2//,/ }; do
        if ! forge-screensaver-run logos | grep -q "^$n "; then
          echo "unknown logo: $n (forge-screensaver logos)" >&2
          exit 2
        fi
      done
      echo "$2" >"$logo_file"
    fi
    ;;
  off) touch "$off_file" ;;
  on) rm -f "$off_file" ;;
  toggle) if [ -e "$off_file" ]; then rm -f "$off_file"; else touch "$off_file"; fi ;;
  status) if [ -e "$off_file" ]; then echo off; else echo on; fi ;;
  why) why ;;
  stop) stop ;;
  __watch) watch ;;
  intro)
    case "${2:-}" in
      on) rm -f "$intro_off" ;;
      off) touch "$intro_off" ;;
      status) if [ -e "$intro_off" ]; then echo off; else echo on; fi ;;
      # the session ends: a login within a minute is a quick re-login
      --bye) date +%s >"$intro_last" ;;
      *) intro ;;
    esac
    ;;
  walls) walls "${2:-}" ;;
  *)
    sed -n '2,/^set -u/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2
    exit 2
    ;;
esac
