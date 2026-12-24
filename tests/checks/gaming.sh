# shellcheck shell=bash
# Kernel, scheduler, tuning, gaming stack, audio and (when attached) NVIDIA.

# --- kernel and schedulers ---
check "kernel-cachyos" sh -c 'uname -r | grep -q cachyos'
check "mitigations-on" sh -c '! grep -qw "mitigations=off" /proc/cmdline'
check "scx-loader-active" systemctl is-active scx_loader
check "sched-ext-lavd" grep -q lavd /sys/kernel/sched_ext/root/ops
check "ananicy-cpp-active" systemctl is-active ananicy-cpp

# --- memory, network, I/O ---
check "max-map-count" test "$(sysctl -n vm.max_map_count)" = 2147483642
check "swappiness-zram" test "$(sysctl -n vm.swappiness)" = 100
check "tcp-bbr" test "$(sysctl -n net.ipv4.tcp_congestion_control)" = bbr
check "qdisc-fq" test "$(sysctl -n net.core.default_qdisc)" = fq
check "thp-madvise" grep -q '\[madvise\]' /sys/kernel/mm/transparent_hugepage/enabled
check "zram-swap" sh -c 'zramctl --noheadings | grep -q zram && grep -q zram /proc/swaps'
check "sda-scheduler-none" grep -q '\[none\]' /sys/block/sda/queue/scheduler
check "ntsync-device" test -c /dev/ntsync

# --- gaming stack ---
check "steam-in-path" command -v steam
check "gamemoded" command -v gamemoded
check "gamemode-renice-wrapper" test -x /run/wrappers/bin/gamemoded
check "gamescope" command -v gamescope
check "mangohud" command -v mangohud
check "proton-ge" sh -c 'nix-store -qR /run/current-system | grep -q proton-ge'
check "games-writable" asuser test -w /games

# --- audio ---
check "pipewire-enabled" sh -c 'systemctl --global is-enabled pipewire.socket | grep -q enabled'
check "pipewire-pulse-enabled" sh -c 'systemctl --global is-enabled pipewire-pulse.socket | grep -q enabled'
check "rtkit" systemctl cat rtkit-daemon.service # D-Bus activated: "linked", not "enabled"
if loginctl show-user "$U" >/dev/null 2>&1; then
  check "pipewire-running" asuser systemctl --user is-active pipewire
fi

# --- NVIDIA: only when the card is attached ---
check "hypr-gpu-env-written" test -f /run/forge/hyprland-gpu.conf
has_nvidia() {
  if command -v lspci >/dev/null; then lspci | grep -qi nvidia; else grep -qx 0x10de /sys/bus/pci/devices/*/vendor; fi
}
if has_nvidia; then
  check "nvidia-driver" test -d /sys/module/nvidia
  check "nvidia-drm-modeset" grep -q Y /sys/module/nvidia_drm/parameters/modeset
  check "nvidia-drm-fbdev" grep -q Y /sys/module/nvidia_drm/parameters/fbdev
  check "nvidia-open" sh -c 'modinfo -F license nvidia | grep -q "Dual MIT/GPL"'
  check "nvidia-smi" nvidia-smi
  check "hypr-nvidia-env" grep -q LIBVA_DRIVER_NAME,nvidia /run/forge/hyprland-gpu.conf
  check "vaapi-nvidia" test -e /run/opengl-driver/lib/dri/nvidia_drv_video.so
else
  check "no-nvidia-modules-failed" sh -c '! systemctl is-failed --quiet systemd-modules-load'
  check "hypr-env-empty-without-nvidia" test ! -s /run/forge/hyprland-gpu.conf
fi
check "mangohud-themed-config" grep -q '^control=mangohud' "$H/.config/MangoHud/MangoHud.conf"
check "mangohud-key" grep -rRq 'forge-gamemode hud' "$H/.config/hypr/"
check "gamemode-auto-real-games-only" bash -c "grep -q 'steam_app_\[0-9\]+\$|^gamescope\$ ]]' \$(readlink -f /etc/profiles/per-user/$U/bin/forge-gamemode)"
check "gamemode-status" asuser bash -lc "forge-gamemode status | grep -Eqx 'on|off'"
