# forge-focus: study mode. Pomodoro rounds (25 minutes of work, 5 of rest by
# default), do not disturb while it runs, a timer pill in the bar, and the
# sites in ~/.config/forge/focus-block.txt blocked until it stops.
#
#   forge-focus toggle | start | stop    (SUPER+F2, the control centre tile)
#   forge-focus pause                    pause or resume the running round
#   forge-focus status                   off, work, break or paused
#   forge-focus bar                      the bar pill (JSON, once a second)
#
# Lengths: WORK=25 and BREAK=5 (minutes) in ~/.config/forge/focus.conf.
# Blocking runs as a small root service (forge-focus-block) that only this
# user may start and stop; it is undone on stop and never survives a reboot.

dir="${XDG_RUNTIME_DIR:-/tmp}/forge"
state="$dir/focus"
conf="${XDG_CONFIG_HOME:-$HOME/.config}/forge/focus.conf"
sounds="/etc/profiles/per-user/$USER/share/sounds/freedesktop/stereo"
mkdir -p "$dir"

WORK=25 BREAK=5
# shellcheck disable=SC1090
[ -r "$conf" ] && . "$conf"
[[ "$WORK" =~ ^[0-9]+$ ]] && [ "$WORK" -gt 0 ] || WORK=25
[[ "$BREAK" =~ ^[0-9]+$ ]] && [ "$BREAK" -gt 0 ] || BREAK=5

# state file: PHASE END LEFT ROUND
#   PHASE work|break, END epoch seconds when it ends (0 while paused),
#   LEFT seconds left when paused, ROUND the work round number
read_state() { phase="" end=0 left=0 round=0; [ -r "$state" ] && read -r phase end left round <"$state"; }
write_state() { echo "$1 $2 $3 $4" >"$state.tmp" && mv -f "$state.tmp" "$state"; }

refresh() {
  pkill -RTMIN+9 -f "forge-focus bar" 2>/dev/null
  eww -c "${XDG_CONFIG_HOME:-$HOME/.config}/eww" ping >/dev/null 2>&1 &&
    forge-pop refresh-cc >/dev/null 2>&1
}

chime() {
  pw-play --volume 0.45 "$sounds/$1.oga" >/dev/null 2>&1 &
}

tell() {
  # critical: shown even though do not disturb is on
  notify-send -a "Study" -u critical -t 8000 -i alarm-symbolic "$1" "$2" >/dev/null 2>&1
}

start() {
  [ -e "$state" ] && return
  swaync-client -D >"$state.dnd" 2>/dev/null
  swaync-client -dn >/dev/null 2>&1
  write_state work $(($(date +%s) + WORK * 60)) 0 1
  systemctl start --no-ask-password forge-focus-block.service >/dev/null 2>&1 ||
    tell "Study mode" "Sites could not be blocked; the timer runs anyway."
  systemctl --user start forge-focus-timer.service >/dev/null 2>&1
  chime service-login
  forge-osd message alarm-symbolic "Study: $WORK minutes" >/dev/null 2>&1
  refresh
}

stop() {
  [ -e "$state" ] || return
  rm -f "$state"
  systemctl stop --no-ask-password forge-focus-block.service >/dev/null 2>&1
  systemctl --user stop forge-focus-timer.service >/dev/null 2>&1
  [ "$(cat "$state.dnd" 2>/dev/null)" = true ] || swaync-client -df >/dev/null 2>&1
  rm -f "$state.dnd"
  forge-osd message alarm-symbolic "Study mode off" >/dev/null 2>&1
  refresh
}

pause() {
  read_state
  [ -n "$phase" ] || return
  local now
  now=$(date +%s)
  if [ "$end" = 0 ]; then
    write_state "$phase" $((now + left)) 0 "$round"
  else
    write_state "$phase" 0 $((end - now)) "$round"
  fi
  refresh
}

# The service behind the timer: switches between work and rest.
tick() {
  while [ -e "$state" ]; do
    read_state
    if [ "$end" != 0 ] && [ "$(date +%s)" -ge "$end" ]; then
      if [ "$phase" = work ]; then
        write_state break $(($(date +%s) + BREAK * 60)) 0 "$round"
        chime complete
        tell "Time for a break" "$BREAK minutes. Round $round done."
      else
        write_state work $(($(date +%s) + WORK * 60)) 0 $((round + 1))
        chime bell
        tell "Back to work" "Round $((round + 1)): $WORK minutes."
      fi
      refresh
    fi
    sleep 1
  done
}

bar() {
  # Ticks every second only while a timer runs; when off or paused it waits
  # for the RTMIN+9 nudge that start/stop/pause send, and prints only changes.
  local last="" line nap sp
  while :; do
    read_state
    nap=3600
    if [ -z "$phase" ]; then
      line='{"text": "", "class": "off"}'
    else
      local now s cls icon tip
      now=$(date +%s)
      if [ "$end" = 0 ]; then s=$left cls=paused; else s=$((end - now)) cls=$phase nap=1; fi
      [ "$s" -lt 0 ] && s=0
      case "$cls" in
        work) icon="󱎫" tip="Studying, round $round" ;;
        break) icon="󰾪" tip="Break" ;;
        *) icon="󰏤" tip="Paused" ;;
      esac
      line=$(printf '{"text": "<span font_family=\\"Symbols Nerd Font Mono\\">%s</span> %02d:%02d", "class": "%s", "tooltip": "%s. Click: pause or resume. Right click: stop."}' \
        "$icon" $((s / 60)) $((s % 60)) "$cls" "$tip")
    fi
    [ "$line" != "$last" ] && printf '%s\n' "$line" && last=$line
    sleep "$nap" &
    sp=$!
    wait "$sp"
    kill "$sp" 2>/dev/null
  done
}

case "${1:-}" in
  start) start ;;
  stop) stop ;;
  toggle) if [ -e "$state" ]; then stop; else start; fi ;;
  pause) pause ;;
  tick) tick ;;
  bar) trap ':' RTMIN+9 2>/dev/null; bar ;;
  status)
    read_state
    if [ -z "$phase" ]; then echo off; elif [ "$end" = 0 ]; then echo paused; else echo "$phase"; fi
    ;;
  *) echo "usage: forge-focus toggle|start|stop|pause|status|bar" >&2; exit 2 ;;
esac
