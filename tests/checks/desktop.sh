# shellcheck shell=bash
# --- desktop: Hyprland, HyDE dotfiles, SDDM, zsh ---
H=/home/$U
hypr_user_conf=$H/.config/hypr/hyprland.lua # HyDE's user file (Lua config since Hyprland 0.56)

# Display manager up and the autologin session running
check "display-manager" systemctl is-active display-manager
check "sddm-theme-forge" test -f /run/current-system/sw/share/sddm/themes/forge/Main.qml
check "hyprland-running" pgrep -u "$U" -f "(^|/)\.?Hyprland(-wrapped)?( |$)"
check "waybar-running" pgrep -u "$U" -f waybar

# HyDE files are real, user-owned, writable copies (wallbash rewrites them)
check "hypr-conf-exists" test -f "$hypr_user_conf"
check "hypr-conf-not-store" bash -c "[ ! -L '$hypr_user_conf' ] && [[ \"\$(realpath '$hypr_user_conf')\" != /nix/store/* ]]"
check "hypr-conf-writable" asuser test -w "$hypr_user_conf"
check "hyde-entry-point" test -f "$H/.local/share/hypr/hyde.lua"
check "hyde-lib-writable" asuser test -w "$H/.local/lib/hyde/theme.switch.sh"
check "hyde-installed-from" test -s "$H/.config/hyde/.installed-from"

# Other modules' Hyprland snippets are loaded
check "forge-hook" grep -qF '/hypr/forge.lua")' "$hypr_user_conf"
check "forge-loader" test -f "$H/.config/hypr/forge.lua"
check "forge-desktop" test -f "$H/.config/hypr/forge/desktop.lua"

# hyde-shell, its interpreters and the theme state built at activation
check "hyde-shell" asuser bash -lc "command -v hyde-shell"
check "hyde-shell-init" asuser bash -lc "hyde-shell init >/dev/null"
check "hyq" asuser bash -lc "command -v hyq"
check "hyde-python" asuser "$H/.local/state/hyde/python_env/bin/python" -c "import gi, pulsectl, requests"
check "hyde-lua" asuser "$H/.local/state/hyde/lua_env/bin/lua" -e 'require("lfs"); require("lgi")'
check "hyde-theme" bash -c "ls -d '$H/.config/hyde/themes/'*/ | grep -q ."
check "hyde-theme-state" test -s "$H/.local/state/hyde/lua_state/hypr_theme.lua"
check "hyde-colours" test -s "$H/.local/state/hyde/lua_state/colors.lua"

# Shell
check "login-shell-zsh" bash -c "getent passwd '$U' | cut -d: -f7 | grep -q zsh"
check "zshrc-hyde" test -f "$H/.config/zsh/.zshrc"
for bin in starship eza bat fzf zoxide rg fd btop fastfetch duf; do
  check "bin-$bin" asuser bash -lc "command -v $bin"
done

# Never sleep: a VM with a passed-through GPU does not come back from suspend
check "suspend-masked" test "$(systemctl is-enabled suspend.target 2>&1)" = masked
check "no-suspend-sleep-conf" bash -c "systemd-analyze cat-config systemd/sleep.conf | grep -qx 'AllowSuspend=no'"
check "single-idle-daemon" test "$(pgrep -u "$U" -c -f '(^|/)\.?hypridle(-wrapped)?( |$)')" = 1
check "hypridle-no-suspend" bash -c "! grep -E '^[^#]*systemctl suspend' '$H/.config/hypr/hypridle.conf'"

# Desktop polish: scaling, default apps, launcher, motion, HyDE patches
check "monitor-scale" asuser bash -c 'HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1) hyprctl -j monitors | jq -e "map(select(.name != \"FALLBACK\")) | all(.scale == 1)"'
check "xwayland-zero-scaling" asuser bash -c 'HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1) hyprctl -j getoption xwayland:force_zero_scaling | jq -e ".bool == true or .int == 1"'
check "explorer-is-dolphin" test "$(asuser xdg-mime query default inode/directory)" = org.kde.dolphin.desktop
check "launcher-entry-visible" grep -q 'enabled:[[:space:]]*true' "$H/.config/rofi/themes/forge-launcher.rasi"
check "launcher-selected" grep -qE '^rofiStyle="[^"]+"$' "$H/.local/state/hyde/staterc"
check "animation-preset" grep -q forge-motion "$H/.local/state/hyde/lua_state/animations.lua"
check "dcol-cache-fixed" grep -qF -- '-lt 89 ]' "$H/.local/lib/hyde/wallpaper/cache.sh"
# (pictographs, dingbats, misc symbols and technical such as U+2328 keyboard,
# and the emoji presentation selector U+FE0F); # comment lines do not count
check "no-colour-emoji-ui" bash -c "! grep -rlP '^[^#]*[\x{1F000}-\x{1FAFF}\x{2300}-\x{23FF}\x{2600}-\x{27BF}\x{2B50}\x{2B55}\x{FE0F}]' '$H/.local/lib/hyde' '$H/.config/hypr' '$H/.config/waybar' '$H/.config/rofi' '$H/.local/share/hyde/rofi' /etc/profiles/per-user/$U/bin/forge-* --exclude=emoji-picker.sh --exclude=glyph-picker.sh --exclude='*.png' 2>/dev/null | grep -q ."

# Readable bar and menus on any wallpaper: text reaches WCAG AA on the panel
check "contrast-hook" asuser bash -c 'grep -q forge-contrast ~/.local/share/wallbash/theme/waybar.dcol && grep -q forge-contrast ~/.local/share/wallbash/theme/rofi.dcol'
check "bar-text-contrast" asuser bash -c '
  rgb() { sed -nE "s/.*@define-color $1 rgba\(([0-9]+),([0-9]+),([0-9]+),.*/\1 \2 \3/p" ~/.config/waybar/theme.css; }
  read -r br bgc bb <<<"$(rgb main-bg)"; read -r fr fg fb <<<"$(rgb main-fg)"
  awk -v a="$br $bgc $bb" -v b="$fr $fg $fb" "function ch(c){c/=255; return c<=0.03928 ? c/12.92 : ((c+0.055)/1.055)^2.4}
    function L(s, p){split(s,p,\" \"); return 0.2126*ch(p[1])+0.7152*ch(p[2])+0.0722*ch(p[3])}
    BEGIN{x=L(a); y=L(b); r=(x>y)?(x+0.05)/(y+0.05):(y+0.05)/(x+0.05); exit !(r>=4.5)}"'

# Terminal colours (forge-contrast --kitty): red/green/yellow stay red, green
# and yellow on every wallpaper, and every colour is readable on kitty's
# background: 1-7 and 9-15 at least 4.5:1, the dim grey (8) 3:1. The ratios
# are computed here, apart from forge-contrast, from the file kitty reads.
kitty_contrast() { # FILE -> "lowest-of-1-7/9-15 colour-8 red-hue green-hue yellow-hue"
  awk 'function ch(c){c/=255; return c<=0.03928 ? c/12.92 : ((c+0.055)/1.055)^2.4}
    function L(h){return 0.2126*ch(strtonum("0x" substr(h,1,2)))+0.7152*ch(strtonum("0x" substr(h,3,2)))+0.0722*ch(strtonum("0x" substr(h,5,2)))}
    function R(a,b){a=L(a); b=L(b); return a>b ? (a+0.05)/(b+0.05) : (b+0.05)/(a+0.05)}
    function hue(h,  r,g,b,mx,mn,d,x){r=strtonum("0x" substr(h,1,2)); g=strtonum("0x" substr(h,3,2)); b=strtonum("0x" substr(h,5,2))
      mx=r; if(g>mx)mx=g; if(b>mx)mx=b; mn=r; if(g<mn)mn=g; if(b<mn)mn=b; d=mx-mn; if(d==0) return -1
      if(mx==r) x=(g-b)/d; else if(mx==g) x=2+(b-r)/d; else x=4+(r-g)/d; x*=60; return x<0 ? x+360 : x}
    $1 ~ /^(background|color[0-9]+)$/ {sub("#","",$2); c[$1]=$2}
    END{m=99; for(i=1;i<16;i++) if(i!=8){r=R(c["color" i], c["background"]); if(r<m)m=r}
      printf "%.2f %.2f %d %d %d\n", m, R(c["color8"], c["background"]), hue(c["color1"]), hue(c["color2"]), hue(c["color3"])}' "$1"
}
# readable, and the three semantic colours keep their hue family
kitty_ok() { kitty_contrast "$1" | awk '{r=$3; exit !($1>=4.5 && $2>=3 && (r<=20 || r>=340) && $4>=95 && $4<=160 && $5>=30 && $5<=65)}'; }
check "kitty-contrast-hook" grep -q 'forge-contrast --kitty' "$H/.local/share/wallbash/theme/kitty.dcol"
check "kitty-ansi-contrast" kitty_ok "$H/.config/kitty/theme.conf"
# The same rules on four sample wallpapers: dark warm, dark cool, light and
# very saturated (printed, so a change in the palette shows in the log)
kitty_tmp=$(asuser mktemp -d)
kitty_sample() { # NAME BG FG then the four wallpaper colours
  { printf 'foreground              #%s\nbackground              #%s\n' "$3" "$2"
    for w in "$4" "$5" "$6" "$7"; do printf '# forge-wall c #%s\n' "$w"; done
    for i in $(seq 0 15); do printf 'color%-6s #000000\n' "$i"; done; } >"$kitty_tmp/$1.in"
  asuser forge-contrast --kitty "$kitty_tmp/$1" "$kitty_tmp/$1.in" 2>/dev/null
  printf '     %-6s %s  (min 1-7/9-15, 8, hue of red green yellow)\n' "$1" "$(kitty_contrast "$kitty_tmp/$1" 2>/dev/null)"
  printf '            %s\n' "$(sed -nE 's/^color([0-9]+) +#(.*)/\1:\2/p' "$kitty_tmp/$1" 2>/dev/null | tr '\n' ' ')"
  check "kitty-sample-$1" kitty_ok "$kitty_tmp/$1"
}
kitty_sample warm 23170D FFFFFF 23170D 7C1708 E51906 F15B09
kitty_sample cool 112033 FFFFFF 112033 2F4C7A 879CD4 CFAEBB
kitty_sample light F2EEE6 101010 F2EEE6 C9A37A 6E8B5A 3E6A8F
kitty_sample vivid 0A0020 FFFFFF 0A0020 FF00C8 00F0FF FFE600
rm -rf "$kitty_tmp"

# Wallpaper picker: categories from folders, cached thumbnails, bound key
check "wallpicker-installed" asuser bash -lc "command -v forge-wallpicker"
check "wallpicker-theme" test -s "$H/.config/rofi/themes/forge-wallgrid.rasi"
check "wallpicker-bound" grep -q 'SUPER + SHIFT + W", hl.dsp.exec_cmd("forge-wallpicker")' "$H/.config/hypr/forge/desktop.lua"
check "wallpicker-single-bind" asuser bash -c 'HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1) hyprctl -j binds | jq -e "[.[] | select(.key == \"W\" and .modmask == 65)] | length == 1"'

# Motion: the forge preset is loaded and nothing animates in a loop
check "motion-workspaces" asuser bash -c 'HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1) hyprctl -j animations | jq -e "[.[0][] | select(.name == \"workspaces\" or .name == \"windowsIn\")] | length == 2 and all(.overridden and (.bezier | startswith(\"forge\")))"'
check "motion-no-loop" bash -c "! grep -q '\"loop\"' '$H/.config/hypr/lua/animations/forge-motion.lua'"

# Bar icons follow the palette: no coloured applet icons in the tray
check "no-nm-applet-tray" bash -c "! pgrep -u '$U' -x nm-applet"
check "no-blueman-tray" asuser bash -c "dconf read /org/blueman/general/plugin-list | grep -q '!StatusNotifierItem'"
check "udiskie-no-tray" bash -c "! pgrep -u '$U' -af udiskie | grep -q smart-tray"

# Bar popovers (eww): installed, palette present, bound to the bar modules
check "popover-installed" asuser bash -lc "command -v forge-pop && command -v eww"
check "popover-palette" test -s "$H/.config/eww/colors.scss"
check "popover-sound-bound" grep -q 'forge-pop toggle sound' "$H/.config/waybar/config.jsonc"
check "popover-audio-state" asuser bash -lc "XDG_RUNTIME_DIR=/run/user/\$(id -u) forge-pop audio | jq -e 'has(\"vol\") and has(\"sinks\")'"
check "popover-transparent-window" grep -q 'background-color: transparent' "$H/.config/eww/eww.scss"
check "popover-blur-ignore-alpha" grep -q 'forge_pop_blur.*ignore_alpha' "$H/.config/hypr/forge/desktop.lua"

# Mini-player: installed, reserved in the bar, no Sunshine tray icon
check "media-installed" asuser bash -lc "command -v forge-media && command -v playerctl"
check "media-slot" grep -q 'forge-media watch' "$H/.config/waybar/config.jsonc"
check "media-watcher-single" test "$(pgrep -u "$U" -fc 'forge-media watch')" -le 2
check "sunshine-no-tray" asuser bash -c 'f=$(systemctl --user cat sunshine.service | grep -oE "/nix/store/[^\" ]*sunshine.conf" | head -1); grep -qx "system_tray=disabled" "$f"'

# Status modules, clipboard and launcher styles
check "status-installed" asuser bash -lc "command -v forge-status && command -v forge-clip"
check "status-modules" bash -c "grep -q 'forge-status system' '$H/.config/waybar/config.jsonc' && grep -q 'forge-status sunshine' '$H/.config/waybar/config.jsonc'"
check "system-json" asuser bash -lc "eww -c ~/.config/eww get system | jq -e 'has(\"cpu\") and has(\"gpu\")'"
check "services-example-only" bash -c "f=\$(readlink -f '$H/.config/forge/services.example.toml'); grep -E '^[A-Za-z].*= *\"https://' \"\$f\" | grep -vq '\\.example\"' && exit 1; exit 0"
check "launcher-not-pinned" bash -c "! grep -qx 'style = \"forge-launcher\"' '$H/.config/hyde/config.toml'"
check "styles-show-entry" bash -c "! grep -Pzo 'entry\s*\{[^}]*enabled:\s*false' '$H'/.local/share/hyde/rofi/themes/style_*.rasi | grep -q ."

# Notifications, control centre, game mode, dock, search, shots,
# games, EQ, updates, batteries, app keys, drop-down terminal, motion
check "swaync-running" asuser bash -c "busctl --user status org.freedesktop.Notifications | grep -q '^Comm=.*swaync'"
check "swaync-forge-style" bash -c "grep -q forge-colors.css '$H/.config/swaync/user-style.css' && test -s '$H/.config/swaync/forge-colors.css'"
check "notify-module" grep -q 'swaync-client -swb' "$H/.config/waybar/config.jsonc"
check "cc-module" grep -q 'forge-pop toggle cc' "$H/.config/waybar/config.jsonc"
check "cc-state" asuser bash -lc "forge-pop cc | jq -e 'has(\"dnd\") and has(\"game\") and has(\"night\")'"
check "network-icon-only" bash -c "! jq -r '.network.format // empty' <(grep -v '^//' '$H/.config/waybar/config.jsonc') | grep -q bandwidth"
check "one-bar" asuser bash -c "test \$(pgrep -cx .waybar-wrapped || pgrep -cx waybar) -le 1"
check "gamemode-tool" asuser bash -lc "forge-gamemode status | grep -qx off"
check "gamemode-hooks" grep -q 'forge-gamemode auto-on' /etc/gamemode.ini
check "gamemode-watch" asuser bash -c "pgrep -f 'forge-gamemode watch' >/dev/null"
check "dock-running" asuser systemctl --user -q is-active forge-dock.service
check "spotlight-bound" grep -rRq 'forge-spotlight' "$H/.config/hypr/"
check "shots-tools" asuser bash -lc "command -v forge-shot satty wf-recorder"
check "games-tool" asuser bash -lc "command -v forge-games"
check "eq-tool" asuser bash -lc "forge-eq get | grep -Eqx 'flat|music|movies|games'"
check "updates-timer" asuser systemctl --user is-enabled forge-updates.timer
check "upower" systemctl is-active upower.service
check "raise-keys" grep -rRq "open or focus" "$H/.config/hypr/"
check "dropterm-rule" grep -rRq 'forge-dropterm' "$H/.config/hypr/"
check "awww-transitions" grep -q 'xtrans=wipe xangle=0' "$H/.local/lib/hyde/wallpaper.awww.sh"
check "hyprlock-anim" grep -q 'animation = fadeIn, 1, 4, forgeOut' "$H/.local/share/hypr/hyprlock.conf"
check "hyprlock-forge-layout" bash -c "grep -q forge-lockmedia '$H/.config/hypr/hyprlock/HyDE.conf' && grep -q 'hide_cursor = true' '$H/.config/hypr/hyprlock/HyDE.conf'"
check "services-paused-field" grep -q 'paused_when_pc' "$H/.config/forge/services.example.toml"
check "clock-one-format" bash -c "PATH=/run/current-system/sw/bin:/etc/profiles/per-user/$U/bin:$PATH; jq -e '.clock[\"format-alt\"] == .clock.format' <(grep -vE '^[[:space:]]*//' '$H/.config/waybar/config.jsonc') >/dev/null"
check "osd-running" asuser systemctl --user -q is-active forge-osd.service
check "osd-keys" grep -rRq 'forge-osd up' "$H/.config/hypr/"
check "wall-settings" asuser bash -lc "forge-wallsettings get transition | grep -Eqx 'auto|grow|wipe|fade|random'"
check "wall-picker-settings" bash -c "grep -q 'forge-wallpicker --settings' \$(readlink -f /etc/profiles/per-user/$U/bin/forge-wallsettings)"
check "slideshow-timer" asuser systemctl --user is-enabled forge-slideshow.timer
check "session-timer" asuser systemctl --user is-enabled forge-session.timer
check "session-saved" asuser bash -lc "forge-session save && jq -e 'type == \"array\"' \${XDG_STATE_HOME:-\$HOME/.local/state}/forge/session.json"
check "rec-key-alt" grep -rRq 'SUPER + ALT + R' "$H/.config/hypr/"
check "rec-bar-click-stops" grep -q 'forge-shot click' "$H/.config/waybar/config.jsonc"
check "switcher-running" asuser systemctl --user -q is-active forge-switcher.service
check "switcher-alt-tab" asuser bash -c 'export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1); for i in $(seq 15); do hyprctl binds | grep -q "Open Switch" && exit 0; sleep 1; done; exit 1'
check "corners-running" asuser systemctl --user -q is-active forge-corners.service
check "app-workspaces" grep -rRq 'forge_home_' "$H/.config/hypr/"
check "pip-rule" grep -rRq 'forge_pip' "$H/.config/hypr/"
check "kdeconnect" bash -c "command -v kdeconnect-cli >/dev/null"
check "kdeconnect-not-global" bash -c "! iptables -S nixos-fw 2>/dev/null | grep -- '--dport 1714' | grep -qv -- '-i '"
check "switcher-service" asuser systemctl --user is-enabled forge-switcher.service
check "hyprshell-notices-hidden" grep -q '"hyprshell"' "$H/.config/swaync/config.json"
check "alerts-service" asuser systemctl --user is-enabled forge-alerts.service
check "alerts-private-file-not-in-repo" bash -c "! git -C '$(cd "$(dirname "$0")/.." && pwd)' ls-files 2>/dev/null | grep -q '/ntfy.env$\|^ntfy.env$'"
check "calendar-timer" asuser systemctl --user is-enabled forge-calendar.timer
check "calendar-json" asuser bash -lc "forge-calendar --no-fetch && jq -e 'type == \"array\"' ~/.cache/forge/calendar.json"
check "ocr-tool" asuser bash -lc "command -v forge-ocr && grep -q spa \$(readlink -f \$(command -v forge-ocr))"
check "sound-theme" test -e "/etc/profiles/per-user/$U/share/sounds/freedesktop/stereo/message.oga"
check "sound-watch" asuser systemctl --user -q is-active forge-sound-watch.service
check "spotlight-gtk" bash -c "grep -q 'forge-spotlight.py' \$(readlink -f /etc/profiles/per-user/$U/bin/forge-spotlight)"
check "launchpad-style" test -s "$H/.local/share/hyde/rofi/themes/forge-launchpad.rasi"
check "overview-key" grep -rRq 'SUPER + TAB", hl.dsp.exec_cmd("forge-switcher overview")' "$H/.config/hypr/"
check "overview-socket" asuser bash -c "export HYPRLAND_INSTANCE_SIGNATURE=\$(ls -t \"\$XDG_RUNTIME_DIR/hypr\" | head -1); grep -q OpenOverview \$(readlink -f \$(command -v forge-switcher))"

# Live compositor state (needs the session running).
hypr() { asuser bash -c "export HYPRLAND_INSTANCE_SIGNATURE=\$(ls -t \"\$XDG_RUNTIME_DIR/hypr\" | head -1); $1"; }
check "main-screen-at-origin" hypr "hyprctl -j monitors | jq -e '.[] | select(.name == \"DP-1\") | .x == 0 and .y == 0' | grep -qx true"
check "f12-single-bind" hypr "[ \"\$(hyprctl -j binds | jq '[.[] | select(.key == \"F12\" and .modmask == 0)] | length')\" = 1 ]"
check "super-a-follows-style" hypr "hyprctl -j binds | jq -e '.[] | select(.key == \"A\" and .modmask == 64) | .description | test(\"SUPER\\\\+SHIFT\\\\+A\")' | grep -qx true"
check "launcher-list-style-not-offered" test ! -e "$H/.local/share/hyde/rofi/themes/forge-launcher.rasi"
check "super-v-clipboard" hypr "hyprctl -j binds | jq -e '.[] | select(.key == \"V\" and .modmask == 64) | .description | test(\"clipboard\")' | grep -qx true"
check "one-bar" asuser bash -c "[ \"\$(pgrep -c -x .waybar-wrapped)\" = 1 ]"
check "gtk-theme-wallbash" grep -qx 'gtk-theme-name=Wallbash-Gtk' "$H/.config/gtk-3.0/settings.ini"
check "dolphin-places-seeded" grep -q '^\[PlacesPanel\]' "$H/.config/dolphinrc"
check "wallpaper-one-player" asuser bash -c '[ "$(pgrep -u "$(id -u)" -f "/bin/mpvpaper( |\$)" | wc -l)" -le 1 ]'
check "colour-step-borders-early" grep -q 'forge_recolor_early = true' "$H/.local/lib/hyde/color.set.sh"
check "colour-step-no-restarts" bash -c "grep -q 'forge-dock reload' '$H/.local/share/wallbash/theme/waybar.dcol' && ! grep -q 'forge-dock restart' '$H/.local/share/wallbash/theme/waybar.dcol'"
check "bar-not-restarted-on-recolour" bash -c "! grep -q 'hyde-shell waybar --update' $H/.local/share/wallbash/theme/waybar.dcol"
check "bar-theme-not-empty" bash -c "[ -s '$H/.config/waybar/theme.css' ] && grep -q '@define-color main-bg' '$H/.config/waybar/theme.css' && grep -q -- '--install' '$H/.local/share/wallbash/theme/waybar.dcol'"
check "wallpaper-folders-listed" bash -c "for d in $H/Pictures/Wallpapers/*/; do case \$d in *-animated/|*/Favorites/) continue ;; esac; grep -qF \"\${d%/}\\\"\" $H/.config/hyde/config.toml || exit 1; done"
check "tray-symbolic" grep -q 'gtk-icon-style: symbolic' "$H/.config/waybar/styles/forge.css"
check "alerts-token-not-in-ps" bash -c "f=$H/.config/forge/ntfy.env; [ -r \$f ] || exit 0; s=\$(grep -E '^NTFY_(TOKEN|PASS|PASSWORD)=' \$f | head -1 | cut -d= -f2- | tr -d \"\\\"'\"); [ -z \"\$s\" ] || ! ps -eo args | grep -F -- \"\$s\" | grep -vq grep"
