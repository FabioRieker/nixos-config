# Tailscale client. No auth key lives in this repo: log in once with
#   sudo tailscale up
# and follow the link. The node key is kept in /var/lib/tailscale.
_: {
  services.tailscale = {
    enable = true;
    openFirewall = true; # UDP port for direct (non-relayed) connections

    # "client" loosens reverse-path filtering so routes advertised by other
    # nodes (subnet routers, exit nodes) work.
    useRoutingFeatures = "client";

    # `extraUpFlags` only apply with an auth key, so use `tailscale set`,
    # which a oneshot unit runs on every boot. Use the tailnet's DNS
    # (MagicDNS) and the routes other nodes advertise: the self-hosted
    # services and their DNS server sit on a subnet this PC only reaches
    # through a subnet router. Turning routes off broke their names.
    extraSetFlags = [
      "--accept-routes=true"
      "--accept-dns"
    ];
  };
}
