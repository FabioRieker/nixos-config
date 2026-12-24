# KDE Connect: files, links, clipboard and media control with a phone.
# Pairing is done from the phone. Its ports (1714-1764) are open only on the
# local network card and on Tailscale, never on every interface.
{ lib, pkgs, ... }:
let
  ports = [
    {
      from = 1714;
      to = 1764;
    }
  ];
  lan = [
    "en+"
    "eth+"
  ];
in
{
  # Installed directly instead of through programs.kdeconnect, which opens
  # the ports on every interface.
  environment.systemPackages = [ pkgs.kdePackages.kdeconnect-kde ];
  networking.firewall.interfaces = lib.genAttrs ([ "tailscale0" ] ++ lan) (_: {
    allowedTCPPortRanges = ports;
    allowedUDPPortRanges = ports;
  });
}
