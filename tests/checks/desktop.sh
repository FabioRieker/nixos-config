# shellcheck shell=bash
# --- desktop: Hyprland, HyDE dotfiles, SDDM, zsh ---
H=/home/$U
hypr_user_conf=$H/.config/hypr/hyprland.lua # HyDE's user file (Lua config since Hyprland 0.56)

# Display manager up and the autologin session running
check "display-manager" systemctl is-active display-manager
check "sddm-theme-corners" test -f /run/current-system/sw/share/sddm/themes/Corners/Main.qml
check "hyprland-running" pgrep -u "$U" -f "bin/.Hyprland-wrapped|bin/Hyprland"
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
