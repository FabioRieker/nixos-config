# Programming tools: languages, build tools, databases, containers.
#
# Nothing here runs in the background: the Docker engine starts on first use
# (modules/core/containers.nix), the IDEs and language servers only while
# open.
{ pkgs, ... }:

{
  home.packages = [ pkgs.lazydocker ];

  # `docker compose` and `docker buildx`: the CLI looks for its plugins here.
  home.file.".docker/cli-plugins/docker-compose".source = "${pkgs.docker-compose}/bin/docker-compose";
  home.file.".docker/cli-plugins/docker-buildx".source = "${pkgs.docker-buildx}/bin/docker-buildx";
}
