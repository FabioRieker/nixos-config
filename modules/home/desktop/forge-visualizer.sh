#!/usr/bin/env bash
# forge-visualizer: a block spectrum (cava) that dances with whatever plays.
#
#   forge-visualizer on|off|toggle   the desktop one: a strip at the bottom of
#                                    the screen, under the windows (off by default)
#   forge-visualizer status          on or off
#   forge-visualizer why             why it is resting now (nothing: it draws)
#   forge-visualizer listen pop      eww: the small one in the control centre and
#   forge-visualizer listen desk     the media popover, and the desktop strip; one
#                                    JSON line per frame, {"r": [rows, top first]}
#   forge-visualizer start           with the session: opens the strip if it is on
#
# cava only runs while it can be seen: for "pop", while the control centre or
# the media popover is open; for "desk", while the strip is on and nothing
# hides it (a fullscreen window, a game, the lock or the screensaver, or
# windows over the whole wallpaper; see forge-wallpause). Both rest when no
# sound plays. cava reads the monitor of the default output, the equaliser
# outputs included; nothing in PipeWire is changed.
set -u

rt="${XDG_RUNTIME_DIR:-/tmp}/forge"
state="${XDG_STATE_HOME:-$HOME/.local/state}/forge/visualizer"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/eww"
mkdir -p "$rt"
e() { eww -c "$cfg" "$@"; }

is_on() { local v=""; read -r v 2>/dev/null <"$state"; [ "$v" = on ]; }

# one pause without starting a process: wait on a pipe nobody writes to
exec {nap}<> <(:)
rest() { read -r -t "$1" -u "$nap" _ || true; }

# FORGE_VISUALIZER_FIFO (tests, previews): read raw 44.1 kHz 16-bit stereo
# from this pipe instead of the sound server, as if it were always playing.
fifo="${FORGE_VISUALIZER_FIFO:-}"

# Is any output playing right now?
playing() { [ -n "$fifo" ] || pactl list short sinks 2>/dev/null | grep -q RUNNING; }

# What keeps the desktop strip from being seen (one word each).
why() {
  is_on || echo off
  forge-wallpause why 2>/dev/null
  hyprctl -j activeworkspace 2>/dev/null | jq -e '.hasfullscreen' >/dev/null 2>&1 && echo fullscreen
  playing || echo silence
}

# Is the place this listener draws in visible now?
visible() {
  case "$1" in
    # forge-pop and forge-media write the open popover here
    pop) local p=""; read -r p 2>/dev/null <"$rt/pop"; [ "$p" = cc ] || [ "$p" = mediapop ] ;;
    desk) is_on && [ -z "$(why | grep -v '^$')" ] ;;
  esac
}

# The bars as JSON rows: cava prints levels 0..8*rows per bar (raw ascii);
# each row shows its eighth of the level as a block character.
draw() { # ROWS
  LC_ALL=C.UTF-8 awk -v rows="$1" -F';' '
    BEGIN { split(" ▁▂▃▄▅▆▇█", b, ""); b[1] = " " }
    !/^[0-9;]+$/ { next }
    {
      out = "{\"r\":["
      for (r = rows - 1; r >= 0; r--) {
        line = ""
        for (i = 1; i < NF; i++) {
          v = $i - 8 * r
          if (v < 0) v = 0
          if (v > 8) v = 8
          line = line b[v + 1]
        }
        out = out "\"" line "\"" (r > 0 ? "," : "")
      }
      print out "]}"
      fflush()
    }'
}

conf() { # MODE BARS ROWS
  local f="$rt/cava-$1.conf"
  cat >"$f" <<EOF
[general]
framerate = 60
bars = $2
sleep_timer = 3
[input]
method = $([ -n "$fifo" ] && echo fifo || echo pipewire)
source = ${fifo:-auto}
[output]
method = raw
raw_target = /dev/stdout
data_format = ascii
ascii_max_range = $((8 * $3))
bar_delimiter = 59
frame_delimiter = 10
channels = mono
[smoothing]
noise_reduction = 70
EOF
  echo "$f"
}

listen() {
  local mode=$1 bars rows check pid=""
  case "$mode" in
    pop) bars=36 rows=2 check=0.25 ;;
    desk) bars=120 rows=4 check=2 ;;
    *) echo "listen pop|desk" >&2; exit 2 ;;
  esac
  local f empty
  f=$(conf "$mode" "$bars" "$rows")
  empty='{"r":[]}'
  echo "$empty"
  stop() { [ -n "$pid" ] && kill "$pid" 2>/dev/null; pid=""; }
  trap 'stop; exit 0' TERM INT HUP
  local quiet=0
  while :; do
    if visible "$mode" && playing; then
      quiet=0
      if [ -z "$pid" ]; then
        cava -p "$f" 2>/dev/null | draw "$rows" &
        pid=$!
      fi
    elif [ -n "$pid" ]; then
      # a short silence (between songs) keeps it going a moment
      quiet=$((quiet + 1))
      if ! visible "$mode" || [ "$quiet" -ge 3 ]; then
        stop
        pkill -u "$(id -u)" -f "^cava -p $f\$" 2>/dev/null
        echo "$empty"
      fi
    fi
    rest "$check"
  done
}

case "${1:-}" in
  on)
    mkdir -p "$(dirname "$state")"
    echo on >"$state"
    e ping >/dev/null 2>&1 || { e daemon >/dev/null 2>&1 && for _ in $(seq 50); do e ping >/dev/null 2>&1 && break; sleep 0.05; done; }
    e open visualizer >/dev/null 2>&1
    echo on
    ;;
  off)
    mkdir -p "$(dirname "$state")"
    echo off >"$state"
    e close visualizer >/dev/null 2>&1
    echo off
    ;;
  toggle) if is_on; then "$0" off; else "$0" on; fi ;;
  status) is_on && echo on || echo off ;;
  why) why ;;
  start) is_on && "$0" on >/dev/null; true ;;
  listen) listen "${2:-}" ;;
  *)
    echo "usage: forge-visualizer on | off | toggle | status | why | start | listen pop|desk" >&2
    exit 2
    ;;
esac
