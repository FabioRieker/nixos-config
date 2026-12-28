# shellcheck shell=bash
# --- the boot splash (pkgs/forge-bootsplash): the ElSeto logo out of dust ---
# What the next boot will show; the splash itself is tried in a throwaway
# machine by tests/bootsplash-vm.nix (screenshots), never by rebooting.
bs_theme=/etc/plymouth/themes/elseto
check "bootsplash-theme-chosen" grep -qx 'Theme=elseto' /etc/plymouth/plymouthd.conf
check "bootsplash-script-theme" grep -qx 'ModuleName=script' "$bs_theme/elseto.plymouth"
bs_frames() { [ "$(find -L "$bs_theme" -name 'frame-*.png' | wc -l)" -ge 40 ] && [ -s "$bs_theme/glow.png" ] && [ -s "$bs_theme/bullet.png" ]; }
check "bootsplash-frames" bs_frames
# it handles a disk password, and never shows the machine's name
check "bootsplash-password-prompt" grep -q 'SetDisplayPasswordFunction' "$bs_theme/elseto.script"
check "bootsplash-no-hostname" bash -c "! grep -qi forge $bs_theme/elseto.script"
check "bootsplash-quiet-boot" grep -qw splash /proc/cmdline
