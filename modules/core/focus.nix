# Study mode's site blocking (forge-focus on the desktop side).
#
# forge-focus-block.service resolves the sites in the user's
# ~/.config/forge/focus-block.txt (or the example list when there is none)
# and drops traffic to their addresses in a table of its own, `inet
# forge_focus`. Stopping the service deletes that table; nothing is written
# to disk, so a reboot always starts unblocked. Only the desktop user may
# start or stop this one unit, through a narrow polkit rule; no sudo.
{
  pkgs,
  lib,
  user,
  ...
}:
let
  example = ../home/desktop/focus-block.example.txt;
  block = pkgs.writeShellApplication {
    name = "forge-focus-block";
    runtimeInputs = with pkgs; [
      nftables
      getent
      gawk
      coreutils
      gnugrep
      gnused
    ];
    text = ''
      list="/home/${user}/.config/forge/focus-block.txt"
      [ -r "$list" ] || list="${example}"
      case "''${1:-}" in
        start)
          v4=() v6=()
          # one host name per line; anything else (comments, junk) is skipped
          while read -r host; do
            for h in "$host" "www.$host"; do
              while read -r ip _; do
                case "$ip" in
                  *:*) v6+=("$ip") ;;
                  *.*) v4+=("$ip") ;;
                esac
              done < <(timeout 5 getent ahosts "$h" 2>/dev/null | awk '{print $1}' | sort -u)
            done
          done < <(grep -oE '^[[:space:]]*[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?\.[A-Za-z]{2,}[[:space:]]*$' "$list" | sed 's/[[:space:]]//g' | sort -u | head -200)
          nft delete table inet forge_focus 2>/dev/null || true
          {
            echo "table inet forge_focus {"
            echo "  set v4 { type ipv4_addr; flags interval; auto-merge; }"
            echo "  set v6 { type ipv6_addr; flags interval; auto-merge; }"
            echo "  chain out { type filter hook output priority 0; policy accept;"
            echo "    ip daddr @v4 reject"
            echo "    ip6 daddr @v6 reject"
            echo "  }"
            echo "}"
          } | nft -f -
          [ ''${#v4[@]} -gt 0 ] && nft add element inet forge_focus v4 "{ $(IFS=,; echo "''${v4[*]}") }"
          [ ''${#v6[@]} -gt 0 ] && nft add element inet forge_focus v6 "{ $(IFS=,; echo "''${v6[*]}") }"
          echo "blocking ''${#v4[@]} IPv4 and ''${#v6[@]} IPv6 addresses"
          ;;
        stop)
          nft delete table inet forge_focus 2>/dev/null || true
          ;;
        *)
          echo "usage: forge-focus-block start|stop" >&2
          exit 2
          ;;
      esac
    '';
  };
in
{
  systemd.services.forge-focus-block = {
    description = "Block distracting sites during study mode";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe block} start";
      ExecStop = "${lib.getExe block} stop";
      # nothing but the firewall table
      ProtectSystem = "strict";
      ProtectHome = "read-only";
      PrivateTmp = true;
      NoNewPrivileges = true;
      CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
        "AF_INET6"
        "AF_NETLINK"
      ];
    };
  };

  # The desktop user may start and stop exactly this unit, nothing else.
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "forge-focus-block.service" &&
          (action.lookup("verb") == "start" || action.lookup("verb") == "stop") &&
          subject.user == "${user}") {
        return polkit.Result.YES;
      }
    });
  '';
}
