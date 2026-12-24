# forge-settings: one short list of the settings apps (the control centre's
# Settings button), in the menus' style.
theme="${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes/forge-launcher.rasi"
pgrep -x rofi >/dev/null && exit 0
pick=$(printf '%s\n' \
  "󰕾  Sound" "󰈀  Network" "󰂯  Bluetooth" "󰄜  Phone" "󰸉  Wallpaper" \
  "󰏘  Appearance (GTK)" "󰏘  Appearance (Qt)" "󰌌  Keyboard shortcuts" |
  rofi -dmenu -i -p Settings -theme "$theme" \
    -theme-str 'window { width: 26em; } listview { lines: 8; } inputbar { children: [ "entry" ]; } element-icon { enabled: false; }')
case "$pick" in
  *Sound) exec pavucontrol ;;
  *Network) exec nm-connection-editor ;;
  *Bluetooth) exec blueman-manager ;;
  *Phone) exec kdeconnect-app ;;
  *Wallpaper) exec forge-wallpicker ;;
  *"(GTK)") exec nwg-look ;;
  *"(Qt)") exec qt6ct ;;
  *shortcuts) exec hyde-shell keybinds_hint ;;
esac
