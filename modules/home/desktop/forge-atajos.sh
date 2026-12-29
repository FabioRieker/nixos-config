# forge-atajos: the keyboard shortcuts on one screen, grouped and in
# Spanish, read from Hyprland's binds as they are now.
#
#   forge-atajos            open it (SUPER+SHIFT+H); any key closes it
#   forge-atajos hold       shown while Super is held (see hold-on); it
#                           takes no keys and goes when Super is let go
#   forge-atajos release    Super let go: close the held one
#   forge-atajos hold-on    also show it when Super alone is held (opt-in)
#   forge-atajos hold-off   only by the key
run="${XDG_RUNTIME_DIR:-/tmp}"
pidf="$run/forge-atajos.pid"
gone="$run/forge-atajos.released"
snippet="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/forge/atajos-hold.lua"
running() { [ -s "$pidf" ] && kill -0 "$(cat "$pidf")" 2>/dev/null; }

case "${1:-open}" in
  release)
    touch "$gone"
    exit 0
    ;;
  hold-on)
    mkdir -p "$(dirname "$snippet")"
    cat >"$snippet" <<'LUA'
-- written by `forge-atajos hold-on`; `forge-atajos hold-off` removes it.
-- Super held alone (Hyprland's long press, input:repeat_delay) shows the
-- shortcuts; letting it go hides them. Super+key combos are untouched.
hl.bind("SUPER + SUPER_L", hl.dsp.exec_cmd("forge-atajos hold"), { long_press = true, description = "[Utilities] atajos de teclado (mantener Super)" })
hl.bind("SUPER + SUPER_L", hl.dsp.exec_cmd("forge-atajos release"), { release = true, non_consuming = true })
LUA
    [ "${2:-}" = --no-reload ] || hyprctl reload >/dev/null 2>&1
    echo "mantener Super muestra los atajos (forge-atajos hold-off para quitarlo)"
    exit 0
    ;;
  hold-off)
    rm -f "$snippet"
    [ "${2:-}" = --no-reload ] || hyprctl reload >/dev/null 2>&1
    exit 0
    ;;
  hold | open) ;;
  *)
    echo 'uso: forge-atajos [open | hold | release | hold-on | hold-off]'
    exit 2
    ;;
esac

if running; then
  [ "$1" = hold ] && exit 0
  kill "$(cat "$pidf")"
  exit 0
fi
rm -f "$gone"
tsv=$(mktemp "$run/forge-atajos.XXXXXX")
hyprctl binds -j | jq -r '.[] | [.modmask, .key, .description, .submap] | @tsv' >"$tsv"
read -r mw mh < <(hyprctl -j monitors 2>/dev/null | jq -r '[.[] | select(.focused)][0] | "\((.width / .scale) | floor) \((.height / .scale) | floor)"')
# a panel on the bottom edge: 72 % wide, 42 % high (the window rule docks it)
w=$((${mw:-1920} * 72 / 100)) h=$((${mh:-1080} * 42 / 100))
class=forge-atajos extra=""
if [ "$1" = hold ]; then
  class=forge-atajos-hold extra="--hold --until-file $gone"
fi
(sleep 3 && rm -f "$tsv") &
# shellcheck disable=SC2016 # expanded by the inner shell
exec kitty --class "$class" --title "Atajos" \
  -o initial_window_width="$w" -o initial_window_height="$h" -o remember_window_size=no \
  -o window_padding_width="8 12 0 12" -o background_opacity=0.84 -o font_size=12 \
  -o hide_window_decorations=yes -o confirm_os_window_close=0 \
  sh -c 'echo $$ >"$1"; forge-ascii atajos "$2" $3; rm -f "$1"' _ "$pidf" "$tsv" "$extra"
