{ pkgs, ... }:
# Movies folder from the media server, over SFTP (sshfs).
#
# The server side is a small container that only offers SFTP to one user, jailed
# in the media folder (movies/ and series/). Anything copied here lands straight
# in the media server's library; everything else stays local.
#
# Nothing about the server lives in this repo. The private part is in
# /var/lib/forge/media-share (root only):
#   id_ed25519   key for the SFTP user (created on this machine, never copied)
#   known_hosts  the server's host key
#   ssh_config   "Host media-share" with HostName, User, IdentityFile,
#                UserKnownHostsFile and IdentitiesOnly yes
# Without those files the mount is simply skipped.
let
  dir = "/var/lib/forge/media-share";
in
{
  system.fsPackages = [ pkgs.sshfs ];
  environment.systemPackages = [ pkgs.sshfs ];

  # A missing include file is ignored by ssh, so this is harmless without it.
  programs.ssh.extraConfig = ''
    Include ${dir}/ssh_config
  '';

  systemd.tmpfiles.rules = [ "d ${dir} 0700 root root -" ];

  # Mounted on first access and released when idle, so a server that is off or
  # unreachable never delays boot or login.
  systemd.mounts = [
    {
      what = "media-share:/peliculas";
      where = "/mnt/movies";
      type = "fuse.sshfs";
      options = builtins.concatStringsSep "," [
        "_netdev"
        "allow_other"
        "uid=1000"
        "gid=100"
        "reconnect"
        "ServerAliveInterval=15"
        "ServerAliveCountMax=3"
        "ConnectTimeout=5"
        "noatime"
      ];
      unitConfig.ConditionPathExists = "${dir}/ssh_config";
    }
  ];
  systemd.automounts = [
    {
      where = "/mnt/movies";
      wantedBy = [ "multi-user.target" ];
      automountConfig.TimeoutIdleSec = "10min";
      unitConfig.ConditionPathExists = "${dir}/ssh_config";
    }
  ];
}
