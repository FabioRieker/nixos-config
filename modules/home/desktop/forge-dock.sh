# forge-dock: the dock at the bottom (nwg-dock-hyprland). It hides itself
# and comes back when the pointer reaches the bottom edge; it lives on the
# "top" layer, so a fullscreen window (a game) always covers it.
#
#   forge-dock start     start it unless it runs
#   forge-dock restart   restart it if it runs (new wallpaper colours)

cfg="${XDG_CONFIG_HOME:-$HOME/.config}/nwg-dock-hyprland"
pinned="${XDG_CACHE_HOME:-$HOME/.cache}/nwg-dock-pinned"

start() {
  pgrep -u "$USER" -x nwg-dock-hyprla >/dev/null && return
  # pinned apps, in order; managed here so the list stays the same
  printf '%s\n' zen-beta kitty org.kde.dolphin intellij-idea \
    steam vesktop com.obsproject.Studio >"$pinned"
  setsid -f nwg-dock-hyprland -d -hd 300 -p bottom -l top -i 44 -mb 10 -nolauncher \
    -s "$cfg/style.css" >/dev/null 2>&1
}

case "${1:-}" in
  start) start ;;
  restart)
    pgrep -u "$USER" -x nwg-dock-hyprla >/dev/null || exit 0
    pkill -u "$USER" -x nwg-dock-hyprla
    for _ in $(seq 20); do pgrep -u "$USER" -x nwg-dock-hyprla >/dev/null || break; sleep 0.05; done
    start
    ;;
  *) echo "usage: forge-dock start|restart" >&2; exit 2 ;;
esac
