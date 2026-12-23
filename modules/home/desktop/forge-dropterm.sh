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
  setsid -f kitty --class forge-dropterm >/dev/null 2>&1
  for _ in $(seq 40); do
    hyprctl -j clients | jq -e '.[] | select(.class == "forge-dropterm")' >/dev/null && break
    sleep 0.05
  done
fi
hyprctl dispatch 'hl.dsp.workspace.toggle_special("dropterm")' >/dev/null
