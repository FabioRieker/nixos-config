# forge-switcher: runs hyprshell (ALT+TAB with window pictures, SUPER+`
# overview) as the user unit forge-switcher.
#
#   forge-switcher start | restart
#
# Its config is copied (not linked) because hyprshell rewrites it when it
# migrates to a newer format; the style follows the wallpaper colours.

src="$1"
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/hyprshell"
running() { systemctl --user -q is-active forge-switcher.service; }

prepare() {
  mkdir -p "$cfg"
  install -m 644 "$cfg/../forge/hyprshell/config.toml" "$cfg/config.toml"
  sed "s|HOME|$HOME|" "$cfg/../forge/hyprshell/styles.css" >"$cfg/styles.css"
}

case "$src" in
  start)
    running && exit 0
    prepare
    systemd-run --user --quiet --collect --unit=forge-switcher --slice=app-graphical.slice \
      --description="Window switcher" "$(command -v hyprshell)" -q run
    ;;
  restart) systemctl --user stop forge-switcher.service 2>/dev/null; "$0" start ;;
  *) echo "usage: forge-switcher start|restart" >&2; exit 2 ;;
esac
