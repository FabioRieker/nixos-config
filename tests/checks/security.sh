# Security defaults: who may steer the Nix daemon, raw input access, routes.
check "nix-trusted-root-only" bash -c "[ \"\$(nix config show trusted-users 2>/dev/null | tr ' ' '\\n' | sort -u | grep .)\" = root ]"
check "user-not-in-input-group" bash -c "! id -nG $U | tr ' ' '\n' | grep -qx input"
check "tailscale-accepts-routes" bash -c "tailscale debug prefs 2>/dev/null | grep -q '\"RouteAll\": true'"
check "servers-resolve" asuser bash -c "h=\$(grep -m1 -o 'https://[^\"/]*' ~/.config/forge/services.toml | cut -d/ -f3); [ -z \"\$h\" ] || getent hosts \"\$h\" >/dev/null"
check "focus-block-polkit-narrow" bash -c "grep -A3 'forge-focus-block.service' /etc/polkit-1/rules.d/*.rules | grep -q 'verb'"
check "focus-block-off" bash -c "! nft list table inet forge_focus >/dev/null 2>&1 || systemctl -q is-active forge-focus-block.service"
check "sunshine-ui-local" bash -c "! iptables -S nixos-fw 2>/dev/null | grep -q -- '--dport 47990'"
