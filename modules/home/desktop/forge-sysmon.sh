# forge-sysmon: the system monitor (SUPER+SHIFT+Escape, the control
# centre): btop with the wallpaper's colours and the GPU, under a header
# with the logo, the time and the uptime; 13 pt on a nearly solid glass so
# it reads well. A floating window, 70 % of
# the screen, centred. The key again closes it; so does q in btop.
pidf="${XDG_RUNTIME_DIR:-/tmp}/forge-sysmon.pid"
if [ -s "$pidf" ] && kill -0 "$(cat "$pidf")" 2>/dev/null; then
  kill "$(cat "$pidf")"
  exit 0
fi
rm -f "$pidf"
read -r mw mh < <(hyprctl -j monitors 2>/dev/null | jq -r '[.[] | select(.focused)][0] | "\((.width / .scale) | floor) \((.height / .scale) | floor)"')
mw=${mw:-1920} mh=${mh:-1080}
w=$((mw * 70 / 100)) h=$((mh * 70 / 100))
# the header: ten rows of about 21 px (13 pt) out of the window's height
head=$(((10 * 21 * 100 + h - 1) / h))
dir=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/forge-sysmon.XXXXXX")
cat >"$dir/btop.sh" <<RUN
echo \$\$ >"$pidf"
exec @btop@ --config "\${XDG_CONFIG_HOME:-\$HOME/.config}/btop/forge-sysmon.conf" --themes-dir "\${XDG_CONFIG_HOME:-\$HOME/.config}/btop/themes"
RUN
cat >"$dir/session" <<SESSION
layout splits
launch --title "Monitor del sistema" forge-ascii header --pid-file "$pidf"
launch --location=hsplit --bias=$((100 - head)) --title btop sh "$dir/btop.sh"
SESSION
(sleep 5 && rm -rf "$dir") &
exec kitty --class forge-sysmon --title "Monitor del sistema" \
  -o initial_window_width="$w" -o initial_window_height="$h" -o remember_window_size=no \
  -o font_size=13 -o background_opacity=0.9 \
  -o enabled_layouts=splits -o draw_minimal_borders=yes -o window_border_width=1px \
  --session "$dir/session"
