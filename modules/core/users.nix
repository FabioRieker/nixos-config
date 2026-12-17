{ pkgs, user, ... }:
{
  users.mutableUsers = true; # password is set by hand with `passwd`, never stored here
  users.users.${user} = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [ "wheel" "networkmanager" "video" "audio" "input" "kvm" ];
  };

  # /etc/nixos points to the repo checkout in the user's home
  systemd.tmpfiles.rules = [ "L+ /etc/nixos - - - - /home/${user}/nixos-config" ];
}
