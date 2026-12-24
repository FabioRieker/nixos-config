# forge-dock: the dock at the bottom (nwg-dock-hyprland). It hides itself
# and comes back when the pointer reaches the bottom edge; it lives on the
# "top" layer, so a fullscreen window (a game) always covers it.
#
#   forge-dock start     start it unless it runs
#   forge-dock reload    read the style again (new wallpaper colours)
#   forge-dock restart   restart it if it runs

pinned="${XDG_CACHE_HOME:-$HOME/.cache}/nwg-dock-pinned"
# runs as the transient user unit forge-dock, like HyDE's own helpers
running() { systemctl --user -q is-active forge-dock.service; }

start() {
  running && return
  # pinned apps, in order; managed here so the list stays the same.
  # ~/.config/forge/dock-pins (one desktop id per line), when present,
  # replaces the list: a machine's own apps stay out of this repo.
  local pins="${XDG_CONFIG_HOME:-$HOME/.config}/forge/dock-pins"
  if [ -s "$pins" ]; then
    grep -v '^[[:space:]]*\(#\|$\)' "$pins" >"$pinned"
  else
    printf '%s\n' zen-beta kitty org.kde.dolphin intellij-idea \
      steam vesktop com.obsproject.Studio >"$pinned"
  fi
  systemd-run --user --quiet --collect --unit=forge-dock --slice=app-graphical.slice \
    --description="Dock" "$(command -v nwg-dock-hyprland)" -d -hd 300 -p bottom -l top -i 48 -mb 11 -nolauncher \
    -s style.css
}

case "${1:-}" in
  start) start ;;
  reload)
    running && systemctl --user kill --kill-whom=main -s HUP forge-dock.service
    exit 0
    ;;
  restart)
    running || exit 0
    systemctl --user stop forge-dock.service
    start
    ;;
  *) echo "usage: forge-dock start|reload|restart" >&2; exit 2 ;;
esac
