# --- extras: media share, RGB, controllers, streaming, containers, snapshots ---

# Movies share: always configured; mounted only when the hypervisor offers it.
check "movies-mount-unit" systemctl cat mnt-movies.mount
check "movies-fstab" grep -qE '^movies[[:space:]]+/mnt/movies[[:space:]]+virtiofs' /etc/fstab
if grep -qs movies /sys/fs/virtiofs/*/tag 2>/dev/null; then
  check "movies-mounted" findmnt -n -t virtiofs /mnt/movies
fi
check "downloads-local" sh -c "! findmnt -n -T /home/$U/Downloads -t virtiofs"
check "movies-gtk-bookmark" grep -q '^file:///mnt/movies ' "/home/$U/.config/gtk-3.0/bookmarks"

# RGB
check "openrgb-bin" command -v openrgb
check "forge-rgb-sync-bin" command -v forge-rgb-sync
check "openrgb-server" systemctl is-active openrgb
check "rgb-path-unit" asuser systemctl --user is-enabled forge-rgb-sync.path
check "rgb-wallbash-template" test -e "/home/$U/.local/share/wallbash/always/forge-rgb.dcol"

# Bluetooth and controllers (the service only starts when an adapter exists)
check "bluetooth-enabled" systemctl is-enabled bluetooth
if [ -n "$(ls -A /sys/class/bluetooth 2>/dev/null)" ]; then
  check "bluetooth-active" systemctl is-active bluetooth
fi
check "xpadneo-module" modinfo hid_xpadneo

# Sunshine: user service enabled, ports open on tailscale0 and nowhere else
check "sunshine-enabled" asuser systemctl --user is-enabled sunshine
sunshine_rules() { nft list ruleset 2>/dev/null | grep -E '47989|47998'; iptables-save 2>/dev/null | grep -E '47989|47998'; }
check "sunshine-fw-tailscale" sh -c "$(declare -f sunshine_rules); sunshine_rules | grep -q tailscale0"
check "sunshine-fw-not-global" sh -c "$(declare -f sunshine_rules); ! sunshine_rules | grep -v tailscale0 | grep -q ."

# Containers
check "podman" command -v podman
check "docker-compat" command -v docker
check "distrobox" command -v distrobox
check "podman-compose" command -v podman-compose

# Snapshots
check "snapper-configs" sh -c "snapper list-configs | grep -qw root && snapper list-configs | grep -qw home"
check "snapper-timeline-timer" systemctl is-active snapper-timeline.timer
check "snapper-root-subvol" btrfs subvolume show /.snapshots
check "snapper-home-subvol" btrfs subvolume show /home/.snapshots

# Apps (installed per user through home-manager)
check "vesktop" test -x "/etc/profiles/per-user/$U/bin/vesktop"
check "obs" test -x "/etc/profiles/per-user/$U/bin/obs"
check "lutris" test -x "/etc/profiles/per-user/$U/bin/lutris"
