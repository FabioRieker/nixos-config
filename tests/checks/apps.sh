# shellcheck shell=bash
# --- apps: dev tools, browser, editor, web apps, tailscale ---
H=/home/$U

for bin in idea android-studio nvim chromium; do
  check "bin-$bin" asuser bash -lc "command -v $bin"
done
check "bin-zen" asuser bash -lc "command -v zen-beta || command -v zen"

# LazyVim config: real, writable files (not store symlinks)
check "git" asuser git --version
check "nvim-config-dir" test -d "$H/.config/nvim/lua"
check "nvim-config-not-store" bash -c "[ ! -L '$H/.config/nvim' ] && [ ! -L '$H/.config/nvim/lua' ] && [[ \"\$(realpath '$H/.config/nvim/init.lua')\" != /nix/store/* ]]"
check "nvim-config-writable" asuser test -w "$H/.config/nvim/lua"
# First run bootstraps lazy.nvim and the plugins (needs network)
check "nvim-lazy-sync" asuser timeout 300 nvim --headless "+Lazy! sync" +qa

# Zen picks up the wallbash palette template
check "zen-wallbash-template" test -e "$H/.config/hyde/wallbash/always/zen.dcol"
check "zen-userchrome" grep -q "hyde/wallbash/zen.css" "$H/.config/zen/default/chrome/userChrome.css"

# Web app launchers (xdg.desktopEntries land in the per-user profile) and keybinds
apps=/etc/profiles/per-user/$U/share/applications
check "desktop-server" test -e "$apps/server.desktop"
check "desktop-assistant" test -e "$apps/assistant.desktop"
check "bind-super-d" grep -q "^bind = SUPER, D, exec, .*forge-server" "$H/.config/hypr/forge/apps.conf"
check "bind-super-c" grep -q "^bind = SUPER, C, exec, .*forge-assistant" "$H/.config/hypr/forge/apps.conf"

check "tailscaled" systemctl is-active tailscaled
