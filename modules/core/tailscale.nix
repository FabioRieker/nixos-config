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
    # which a oneshot unit runs on every boot. Accept advertised subnet
    # routes and the tailnet's DNS (MagicDNS).
    extraSetFlags = [
      "--accept-routes"
      "--accept-dns"
    ];
  };
}
