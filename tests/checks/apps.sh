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

# Zen's theme engine gets the bar's palette (written by forge-contrast)
check "zen-theme-palette" asuser jq -e '.colors | length == 3' "$H/.cache/hyde/wallbash/zen-theme.json"
check "zen-theme-script" bash -c "grep -q zen-theme.json \$(dirname \$(readlink -f /etc/profiles/per-user/$U/bin/zen-beta))/../lib/zen-bin-*/forge.cfg"

# Web app launchers (xdg.desktopEntries land in the per-user profile) and keybinds
apps=/etc/profiles/per-user/$U/share/applications
check "desktop-server" test -e "$apps/server.desktop"
check "desktop-assistant" test -e "$apps/assistant.desktop"
check "bind-super-d" grep -q "^bind = SUPER, D, exec, .*forge-server" "$H/.config/hypr/forge/apps.conf"
check "bind-super-c" grep -q "^bind = SUPER, C, exec, .*forge-assistant" "$H/.config/hypr/forge/apps.conf"

check "tailscaled" systemctl is-active tailscaled

# --- wallpaper colours in more apps ---
W=$H/.local/share/wallbash/always
for t in forge-icons forge-konsole forge-lazygit; do
  check "wallbash-$t" test -e "$W/$t.dcol"
done
# Spotify's colours come from the bar palette (forge-contrast in the waybar hook)
check "spotify-colors-hook" grep -qF -- '--spotify "$HOME/.cache/hyde/wallbash/spotify-colors.css"' "$H/.local/share/wallbash/theme/waybar.dcol"
# Icon theme rendered by the hook, selected everywhere, and fast to rebuild
check "icons-theme-dir" test -e "$H/.local/share/icons/Tela-circle-wallbash/index.theme"
check "icons-no-stale-cache" test ! -e "$H/.local/share/icons/Tela-circle-wallbash/icon-theme.cache"
check "icons-qt6ct" grep -q '^icon_theme=Tela-circle-wallbash$' "$H/.config/qt6ct/qt6ct.conf"
check "icons-hook-fast" asuser bash -c 'rm -f ~/.local/share/icons/Tela-circle-wallbash/.stamp; s=$(date +%s%N); app=$(head -1 ~/.local/share/wallbash/always/forge-icons.dcol | cut -d"|" -f2); "$app" >/dev/null 2>&1 || exit 1; [ $(( ($(date +%s%N) - s) / 1000000 )) -lt 1000 ]'

# Dolphin: terminal panel KPart, thumbnailers, seeded settings, places
check "konsole-kpart" bash -c "ls /etc/profiles/per-user/$U/lib/qt-6/plugins/kf6/parts/konsolepart.so"
check "konsole-hidden" grep -q '^NoDisplay=true' "$H/.local/share/applications/org.kde.konsole.desktop"
check "dolphin-thumbs" bash -c "ls /etc/profiles/per-user/$U/lib/qt-6/plugins/kf6/thumbcreator/{imagethumbnail,ffmpegthumbs,gsthumbnail}.so"
check "dolphin-seeded" test -e "$H/.local/state/forge/dolphin-seed"
check "dolphin-places-games" grep -q 'href="file:///games"' "$H/.local/share/user-places.xbel"
check "restore-servicemenu" test -x "$H/.local/share/kio/servicemenus/forge-restore.desktop"
check "restore-snapper-list" asuser snapper -c home list

# Spotify with Spicetify: colour sheet linked to the wallbash output
check "bin-spotify" asuser bash -lc "command -v spotify"
check "spotify-colors-link" bash -c "readlink \"\$(dirname \"\$(readlink -f /etc/profiles/per-user/$U/bin/spotify)\")/Apps/xpui/colors.css\" | grep -q spotify-colors.css"
check "spotify-colors-file" test -s "$H/.cache/hyde/wallbash/spotify-colors.css"

# VLC default for video, with the qt5ct wrapper and VA-API seeded
check "bin-vlc" asuser bash -lc "command -v vlc && command -v mpv"
check "vlc-default-video" bash -c "[ \"$(asuser xdg-mime query default video/mp4 2>/dev/null)\" = vlc.desktop ]"
check "vlc-qt5ct" grep -q QT_QPA_PLATFORMTHEME "/etc/profiles/per-user/$U/bin/vlc"

# Games install to the games disk
check "steam-library-seed" grep -q '/games/SteamLibrary' "$H/.local/share/Steam/steamapps/libraryfolders.vdf"
check "steam-library-dir" test -e /games/SteamLibrary/libraryfolder.vdf
check "heroic-install-path" grep -q '"/games/Heroic"' "$H/.config/heroic/config.json"
check "lutris-game-path" bash -c "grep -qs 'game_path: /games/Lutris' $H/.local/share/lutris/system.yml $H/.config/lutris/system.yml"

# Passwords picker, lazygit
check "bin-rbw" asuser bash -lc "command -v rbw && command -v forge-passwords"
check "bind-passwords" grep -qE '^bindd? = SUPER SHIFT, B, (.*, )?exec, .*forge-passwords' "$H/.config/hypr/forge/passwords.conf"
check "bin-lg" asuser bash -lc "command -v lg"
check "lazygit-theme-file" test -e "$H/.cache/hyde/wallbash/lazygit.yml"

# Android emulator: KVM usable by the user
check "kvm-device" test -c /dev/kvm
check "kvm-group" bash -c "id -nG $U | grep -qw kvm"
