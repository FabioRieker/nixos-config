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
  lan = [ "en+" "eth+" ];
in
{
  programs.kdeconnect = {
    enable = true;
    package = pkgs.kdePackages.kdeconnect-kde;
  };
  # programs.kdeconnect opens the ports everywhere; keep them per interface
  networking.firewall.allowedTCPPortRanges = lib.mkForce [ ];
  networking.firewall.allowedUDPPortRanges = lib.mkForce [ ];
  networking.firewall.interfaces = lib.genAttrs ([ "tailscale0" ] ++ lan) (_: {
    allowedTCPPortRanges = ports;
    allowedUDPPortRanges = ports;
  });
}
