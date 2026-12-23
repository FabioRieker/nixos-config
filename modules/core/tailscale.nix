# Tailscale client. No auth key lives in this repo: log in once with
#   sudo tailscale up
# and follow the link. The node key is kept in /var/lib/tailscale.
{ ... }:
{
  services.tailscale = {
    enable = true;
    openFirewall = true; # UDP port for direct (non-relayed) connections

    # "client" loosens reverse-path filtering so routes advertised by other
    # nodes (subnet routers, exit nodes) work.
    useRoutingFeatures = "client";

    # `extraUpFlags` only apply with an auth key, so use `tailscale set`,
    # which a oneshot unit runs on every boot. Use the tailnet's DNS
    # (MagicDNS) but not routes other nodes advertise: this PC is already on
    # its own network, and a subnet route would send local traffic through
    # another machine. Set explicitly so an earlier "on" is turned off.
    extraSetFlags = [
      "--accept-routes=false"
      "--accept-dns"
    ];
  };
}
