# shellcheck shell=bash
# --- system polish: boot splash, login screen, wallpaper palette in apps ---
H=/home/$U

# Plymouth splash with our theme, quiet kernel, NVIDIA modules in the initrd
check "plymouth-theme" bash -c 't=$(sed -n "s/^Theme=//p" /etc/plymouth/plymouthd.conf); [ "$t" = elseto ] && test -f "/etc/plymouth/themes/$t/$t.plymouth"'
check "boot-quiet" grep -qw quiet /proc/cmdline
check "boot-splash" grep -qw splash /proc/cmdline
check "plymouth-quit" systemctl is-active plymouth-quit.service
check "initrd-nvidia" bash -c 'grep -q nvidia /run/current-system/kernel-modules/lib/modules/*/modules.dep'

# Login screen: theme installed, state dir owned by the user, synced wallpaper
check "sddm-theme-forge-conf" test -L /run/current-system/sw/share/sddm/themes/forge/theme.conf.user
check "login-state-dir" test "$(stat -c %U /var/lib/forge/login)" = "$U"
check "login-sync" asuser forge-login-sync
check "login-wallpaper" test -s /var/lib/forge/login/wallpaper-blur.jpg
check "login-wallpaper-readable" sudo -u sddm test -r /var/lib/forge/login/wallpaper.jpg

# Wallbash templates for Neovim, IntelliJ IDEA and the login screen
check "wallbash-nvim-template" test -f "$H/.local/share/wallbash/always/forge-nvim.dcol"
check "wallbash-idea-template" test -f "$H/.local/share/wallbash/always/forge-idea.dcol"
check "wallbash-login-template" test -f "$H/.local/share/wallbash/always/forge-login.dcol"
check "nvim-wallbash-spec" test -e "$H/.config/nvim/lua/plugins/wallbash.lua"
check "vesktop-quickcss-dir" test -d "$H/.config/vesktop/settings"
