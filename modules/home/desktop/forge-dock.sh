# forge-dock: the dock at the bottom (nwg-dock-hyprland). It hides itself
# and comes back when the pointer reaches the bottom edge; it lives on the
# "top" layer, so a fullscreen window (a game) always covers it.
#
#   forge-dock start     start it unless it runs
#   forge-dock restart   restart it if it runs (new wallpaper colours)

cfg="${XDG_CONFIG_HOME:-$HOME/.config}/nwg-dock-hyprland"
pinned="${XDG_CACHE_HOME:-$HOME/.cache}/nwg-dock-pinned"
pidf="${XDG_RUNTIME_DIR:-/tmp}/forge-dock.pid"
running() { [ -s "$pidf" ] && kill -0 "$(cat "$pidf")" 2>/dev/null; }

start() {
  running && return
  # pinned apps, in order; managed here so the list stays the same
  printf '%s\n' zen-beta kitty org.kde.dolphin intellij-idea \
    steam vesktop com.obsproject.Studio >"$pinned"
  setsid nwg-dock-hyprland -d -hd 300 -p bottom -l top -i 44 -mb 10 -nolauncher \
    -s "$cfg/style.css" >/dev/null 2>&1 &
  echo $! >"$pidf"
}

case "${1:-}" in
  start) start ;;
  restart)
    running || exit 0
    kill "$(cat "$pidf")"
    for _ in $(seq 20); do running || break; sleep 0.05; done
    start
    ;;
  *) echo "usage: forge-dock start|restart" >&2; exit 2 ;;
esac
