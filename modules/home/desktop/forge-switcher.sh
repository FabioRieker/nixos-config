# forge-switcher: prepares and runs hyprshell (ALT+TAB with window pictures,
# SUPER+` overview) for the user service forge-switcher.
#
#   forge-switcher run        what the service runs
#   forge-switcher overview   open the overview (the top-left hot corner)
#
# The config is copied, not linked, because hyprshell rewrites it when it
# migrates to a newer format; a stable copy also keeps it from retrying (and
# notifying) when a file goes missing.

cfg="${XDG_CONFIG_HOME:-$HOME/.config}/hyprshell"
src="${XDG_CONFIG_HOME:-$HOME/.config}/forge/hyprshell"

case "${1:-}" in
  run)
    mkdir -p "$cfg"
    install -m 644 "$src/config.toml" "$cfg/config.toml"
    sed "s|HOME|$HOME|" "$src/styles.css" >"$cfg/styles.css"
    # a socket left behind by a daemon that died makes hyprshell refuse to start
    rm -f "${XDG_RUNTIME_DIR:-/tmp}/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprshell.sock"
    exec hyprshell -q run
    ;;
  overview) hyprshell -q socat '{"type":"OpenOverview"}' ;;
  *) echo "usage: forge-switcher run|overview" >&2; exit 2 ;;
esac
