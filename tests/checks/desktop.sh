# shellcheck shell=bash
# --- desktop: Hyprland, HyDE dotfiles, SDDM, zsh ---
H=/home/$U
hypr_user_conf=$H/.config/hypr/hyprland.lua # HyDE's user file (Lua config since Hyprland 0.56)

# Display manager up and the autologin session running
check "display-manager" systemctl is-active display-manager
check "sddm-theme-corners" test -f /run/current-system/sw/share/sddm/themes/Corners/Main.qml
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
check "oh-my-zsh" test -r "$H/.oh-my-zsh/oh-my-zsh.sh"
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
check "monitor-scale" asuser bash -c 'HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1) hyprctl -j monitors | jq -e "all(.scale == 1.25)"'
check "xwayland-zero-scaling" asuser bash -c 'HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1) hyprctl -j getoption xwayland:force_zero_scaling | jq -e ".bool == true or .int == 1"'
check "explorer-is-dolphin" test "$(asuser xdg-mime query default inode/directory)" = org.kde.dolphin.desktop
check "launcher-entry-visible" grep -q 'enabled:[[:space:]]*true' "$H/.config/rofi/themes/forge-launcher.rasi"
check "launcher-selected" grep -q 'forge-launcher' "$H/.config/hyde/config.toml"
check "animation-preset" grep -q forge-motion "$H/.local/state/hyde/lua_state/animations.lua"
check "dcol-cache-fixed" grep -qF -- '-lt 89 ]' "$H/.local/lib/hyde/wallpaper/cache.sh"
check "no-colour-emoji-ui" bash -c "! grep -rlP '[\x{1F300}-\x{1FAFF}]' '$H/.local/lib/hyde' '$H/.config/hypr' '$H/.config/waybar' --exclude=emoji-picker.sh --exclude=glyph-picker.sh 2>/dev/null | grep -q ."
