# forge-dropterm: the drop-down terminal (F12). A kitty in the special
# workspace "dropterm" slides down from the top and hides again; the shell
# session is kept. If a fullscreen window has focus (a game, where F12 is
# often Steam's screenshot key) the key is passed to it instead.
fs=$(hyprctl -j activewindow 2>/dev/null | jq -r '.fullscreen // 0')
if [ "${1:-}" != --force ] && [ "$fs" != 0 ] && [ "$fs" != false ]; then
  hyprctl dispatch 'hl.dsp.send_shortcut({mods = "", key = "F12", window = "activewindow"})' >/dev/null
  exit 0
fi
if ! hyprctl -j clients | jq -e '.[] | select(.class == "forge-dropterm")' >/dev/null; then
  # the window rule in forge-desktop.lua puts it in special:dropterm
  # -1: a window of the kitty that is already running (one process for all)
  setsid -f kitty -1 --class forge-dropterm >/dev/null 2>&1
  for _ in $(seq 40); do
    addr=$(hyprctl -j clients | jq -r '.[] | select(.class == "forge-dropterm") | .address')
    [ -n "$addr" ] && break
    sleep 0.05
  done
  # lined up with tiled windows (same left edge and width, just under the
  # bar), 60 % high; in logical pixels from the focused monitor's corner.
  # Set here because kitty's own initial size wins over a size rule.
  read -r mx my mw mh < <(hyprctl -j monitors | jq -r '[.[] | select(.focused)][0] | "\(.x) \(.y) \((.width / .scale) | floor) \((.height / .scale) | floor)"')
  if [ -n "$addr" ] && [ -n "$mw" ]; then
    hyprctl dispatch "hl.dsp.window.resize({x = $((mw - 26)), y = $((mh * 60 / 100)), relative = false, window = \"address:$addr\"})" >/dev/null
    hyprctl dispatch "hl.dsp.window.move({x = $((mx + 13)), y = $((my + 61)), relative = false, window = \"address:$addr\"})" >/dev/null
  fi
fi
hyprctl dispatch 'hl.dsp.workspace.toggle_special("dropterm")' >/dev/null
