{ pkgs, ... }:
# Rootless containers: Podman as a drop-in Docker replacement, plus Distrobox for
# throwaway mutable distros (handy for tools that only ship as .deb/.rpm).
{
  virtualisation.podman = {
    enable = true;
    dockerCompat = true; # `docker` CLI alias and /run/docker.sock
    defaultNetwork.settings.dns_enabled = true; # containers resolve each other by name
    autoPrune = {
      enable = true;
      dates = "weekly";
    };
  };

  environment.systemPackages = with pkgs; [
    distrobox
    podman-compose
  ];
}
