# forge-powermenu: the session menu in text mode (a prototype next to the
# current one): an ElSeto logo and five cards over the blurred wallpaper,
# full screen in kitty. Apagar and Reiniciar ask for a second press.
#
#   forge-powermenu [--dry-run]  open it (again: close it); --dry-run only
#                                prints what would run
#   forge-powermenu adopt        use it for CTRL+ALT+Supr instead of the
#                                current menu (wlogout); reloads Hyprland
#   forge-powermenu unadopt      back to the current menu
#   forge-powermenu status       which menu CTRL+ALT+Supr opens
#
# The bar's power button and the control centre's keep the current menu.
snippet="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/forge/powermenu-adopt.conf"
pidf="${XDG_RUNTIME_DIR:-/tmp}/forge-powermenu.pid"
reload() { [ "${1:-}" = --no-reload ] || hyprctl reload >/dev/null 2>&1 || true; }

case "${1:-}" in
  adopt)
    mkdir -p "$(dirname "$snippet")"
    cat >"$snippet" <<'CONF'
# written by `forge-powermenu adopt`; `forge-powermenu unadopt` removes it
unbind = CTRL ALT, DELETE
bindd = CTRL ALT, DELETE, [Window Management] logout menu, exec, forge-powermenu
CONF
    reload "${2:-}"
    echo "CTRL+ALT+Supr abre ahora el menú nuevo (forge-powermenu unadopt para volver)"
    exit 0
    ;;
  unadopt)
    rm -f "$snippet"
    reload "${2:-}"
    echo "CTRL+ALT+Supr vuelve al menú de siempre"
    exit 0
    ;;
  status)
    if [ -e "$snippet" ]; then echo "adoptado: CTRL+ALT+Supr -> forge-powermenu"; else echo "sin adoptar: CTRL+ALT+Supr -> menú de siempre"; fi
    exit 0
    ;;
  -h | --help)
    echo 'uso: forge-powermenu [--dry-run] | adopt | unadopt | status'
    exit 0
    ;;
esac

# open already: the key closes it
if [ -s "$pidf" ] && kill -0 "$(cat "$pidf")" 2>/dev/null; then
  kill "$(cat "$pidf")"
  exit 0
fi
dry=""
[ "${1:-}" = --dry-run ] && dry=--dry-run
# -1: a window of the kitty that is already running opens at once
# shellcheck disable=SC2016 # expanded by the inner shell
exec kitty -1 --class forge-powermenu --title "Sesión" \
  sh -c 'echo $$ >"$1"; exec forge-powermenu-run $2' _ "$pidf" "$dry"
