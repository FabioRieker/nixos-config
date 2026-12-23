# forge-sound: short interface sounds (freedesktop sound theme).
#
#   forge-sound volume|message|capture|rec-start|rec-stop|plug|unplug
#   forge-sound toggle | status       the control centre switch
#   forge-sound watch                 USB plug/unplug (user service)
#
# Quiet when turned off (~/.config/forge/sounds), in game mode or with Do not
# disturb on.

flag="${XDG_CONFIG_HOME:-$HOME/.config}/forge/sounds"
dir="/etc/profiles/per-user/$USER/share/sounds/freedesktop/stereo"

on() {
  [ "$(cat "$flag" 2>/dev/null)" != off ] || return 1
  [ -e "${XDG_RUNTIME_DIR:-/tmp}/forge/gamemode" ] && return 1
  [ "$(swaync-client -D 2>/dev/null)" = true ] && return 1
  return 0
}

play() {
  on || return 0
  pw-play --volume 0.45 "$dir/$1.oga" >/dev/null 2>&1 &
}

case "${1:-}" in
  volume) play audio-volume-change ;;
  message) play message ;;
  capture) play camera-shutter ;;
  rec-start) play device-added ;;
  rec-stop) play complete ;;
  plug) play device-added ;;
  unplug) play device-removed ;;
  toggle)
    mkdir -p "$(dirname "$flag")"
    if [ "$(cat "$flag" 2>/dev/null)" = off ]; then echo on >"$flag"; else echo off >"$flag"; fi
    ;;
  status) [ "$(cat "$flag" 2>/dev/null)" = off ] && echo off || echo on ;;
  watch)
    # one sound per USB device, not per interface
    udevadm monitor --udev --subsystem-match=usb/usb_device | while read -r _ _ action _; do
      case "$action" in add) "$0" plug ;; remove) "$0" unplug ;; esac
    done
    ;;
  *) echo "usage: forge-sound volume|message|capture|rec-start|rec-stop|plug|unplug|toggle|status|watch" >&2; exit 2 ;;
esac
