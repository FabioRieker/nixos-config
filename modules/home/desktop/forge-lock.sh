#!/usr/bin/env bash
# forge-lock: lock the session with the screensaver lock screen
# (forge-lock-run: the screensaver on every screen, the password prompt on
# any key or mouse movement). hypridle runs it for `loginctl lock-session`
# (after 5 idle minutes, before sleep, and the lock key).
#
# If the lock screen does not lock within 2 seconds, or stops without
# unlocking, hyprlock takes over (Hyprland's misc:allow_session_lock_restore
# lets a new lock screen replace a failed one), so the session is never
# left open.
#
# Settings: the logo of the screensaver (`forge-screensaver logo`) and, in
# ~/.config/forge/screensaver.toml, lock_fps (default 30).
#
# Locked out with a broken lock screen? From a text console (Ctrl+Alt+F3):
#   hyprctl --instance 0 eval 'hl.config({ misc = { allow_session_lock_restore = true } })'
#   hyprctl --instance 0 dispatch 'hl.dsp.exec_cmd("hyprlock")'
# then back with Ctrl+Alt+F1 (or the console Hyprland runs on).
set -u

dir="${XDG_RUNTIME_DIR:-/tmp}/forge"
state="${XDG_STATE_HOME:-$HOME/.local/state}/forge"
conf="${XDG_CONFIG_HOME:-$HOME/.config}/forge/screensaver.toml"
mkdir -p "$dir"

get() { sed -n "s/^$1[[:space:]]*=[[:space:]]*\"\{0,1\}\([^\"#[:space:]]*\).*/\1/p" "$conf" 2>/dev/null | head -1; }
running() { pgrep -u "$(id -u)" -f "$1" >/dev/null; }

# one lock screen at a time
if running 'forge-lock-run( |$)' || running '/bin/hyprlock( |$)|hyprlock-wrapped'; then
  exit 0
fi
exec 9>"$dir/lock.flock"
flock -n 9 || exit 0

fallback() {
  echo "forge-lock: $1; starting hyprlock" >&2
  exec 9>&-
  exec hyprlock
}

# the screensaver window is not needed under the lock
forge-screensaver stop 2>/dev/null

logo=$(cat "$state/screensaver-logo" 2>/dev/null || get logo)
fps=$(get lock_fps)
ready="$dir/lock.ready"
rm -f "$ready"
FORGE_LOCK_READY="$ready" forge-lock-run --logo "${logo:-elegidos}" --fps "${fps:-30}" &
pid=$!
n=0
while [ ! -e "$ready" ] && kill -0 "$pid" 2>/dev/null && [ "$n" -lt 40 ]; do
  sleep 0.05
  n=$((n + 1))
done
if [ ! -e "$ready" ]; then
  kill -9 "$pid" 2>/dev/null
  wait "$pid"
  rc=$?
  # 2: the compositor refused, another lock screen already holds the lock
  [ "$rc" -eq 2 ] && exit 0
  fallback "the lock screen did not lock ($rc)"
fi
wait "$pid"
rc=$?
rm -f "$ready"
[ "$rc" -eq 0 ] || fallback "the lock screen stopped ($rc)"
