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
  *)
    sed -n '2,/^set -u/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2
    exit 2
    ;;
esac
