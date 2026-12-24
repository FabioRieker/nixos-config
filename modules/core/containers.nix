{
  lib,
  pkgs,
  user,
  ...
}:
# Containers, all rootless:
# - Docker (the real engine) for courses and docker-compose projects. It costs
#   nothing until used: the socket at $XDG_RUNTIME_DIR/docker.sock is held by
#   systemd and the daemon starts on the first connection (CLI, lazydocker or
#   an IDE), and stops again when no container has been running for a while.
#   Images and volumes live on the games disk, out of the /home snapshots.
# - Podman stays for its own tools (podman, podman-compose, distrobox), with
#   its own socket, so the two do not fight over `docker`.
let
  dataRoot = "/games/dev/docker";
  settings = {
    data-root = dataRoot;
    log-driver = "local"; # rotated, compressed logs
  };
in
{
  virtualisation.docker.rootless = {
    enable = true;
    setSocketVariable = true; # DOCKER_HOST -> the user's socket
    daemon.settings = settings;
    # No weekly prune: it would wake the engine and leave it running.
    # `docker system prune` by hand when the disk asks for it.
  };

  # Socket activation: systemd listens on docker.sock and hands each
  # connection to the engine, which listens on docker-engine.sock and is
  # started (once) by the first one.
  systemd.user.services.docker = {
    wantedBy = lib.mkForce [ ];
    serviceConfig.ExecStart = lib.mkForce (
      "${pkgs.docker}/bin/dockerd-rootless"
      + " --config-file=${(pkgs.formats.json { }).generate "daemon.json" settings}"
      + " --host=unix://%t/docker-engine.sock"
    );
  };
  systemd.user.sockets.docker-proxy = {
    description = "Docker socket (starts the rootless engine on demand)";
    wantedBy = [ "sockets.target" ];
    unitConfig.ConditionUser = "!root";
    socketConfig = {
      ListenStream = "%t/docker.sock";
      SocketMode = "0600";
    };
  };
  systemd.user.services.docker-proxy = {
    description = "Docker socket proxy";
    requires = [ "docker.service" ];
    after = [ "docker.service" ];
    unitConfig.ConditionUser = "!root";
    serviceConfig.ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd %t/docker-engine.sock";
  };

  # ...and stops again (checked every half hour) when no container runs.
  systemd.user.services.docker-idle = {
    description = "Stop the Docker engine when no container runs";
    unitConfig.ConditionUser = "!root";
    environment.DOCKER_HOST = "unix://%t/docker-engine.sock";
    script = ''
      systemctl --user -q is-active docker.service || exit 0
      [ -z "$(${pkgs.docker}/bin/docker ps -q)" ] || exit 0
      systemctl --user stop docker-proxy.service docker.service
    '';
    path = [ pkgs.systemd ];
    serviceConfig.Type = "oneshot";
  };
  systemd.user.timers.docker-idle = {
    wantedBy = [ "timers.target" ];
    unitConfig.ConditionUser = "!root";
    timerConfig.OnUnitActiveSec = "30min";
    timerConfig.OnActiveSec = "30min";
  };

  # The data root, owned by the user (rootless engine).
  systemd.tmpfiles.rules = [
    "d /games/dev 0755 ${user} users -"
    "d ${dataRoot} 0710 ${user} users -"
  ];

  virtualisation.podman = {
    enable = true;
    defaultNetwork.settings.dns_enabled = true; # containers resolve each other by name
    autoPrune = {
      enable = true;
      dates = "weekly";
    };
  };

  environment.systemPackages = with pkgs; [
    docker-compose # also linked as the `docker compose` plugin (modules/home/dev.nix)
    docker-buildx
    distrobox
    podman-compose
  ];
}
