#!/usr/bin/env bash
# Runtime checks for forge. Run on the machine itself: sudo bash tests/forge-checks.sh
# Each area adds its own file in tests/checks/. Exit code = number of failed checks.
set -u
fails=0
check() { local name=$1; shift; if "$@" >/dev/null 2>&1; then echo "ok   $name"; else echo "FAIL $name"; fails=$((fails + 1)); fi; }
U=${FORGE_USER:-elseto}
asuser() { (cd / && sudo -u "$U" env XDG_RUNTIME_DIR="/run/user/$(id -u "$U")" HOME="/home/$U" \
  PATH="/etc/profiles/per-user/$U/bin:/run/wrappers/bin:/run/current-system/sw/bin" "$@"); }

# --- base ---
check "nixos" test -e /etc/NIXOS
check "etc-nixos-link" test "$(readlink /etc/nixos)" = "/home/$U/nixos-config"
check "games-disk" findmnt -n /games

for f in "$(dirname "$0")"/checks/*.sh; do [ -e "$f" ] && . "$f"; done

echo "$fails failed"
exit "$fails"
