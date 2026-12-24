{ pkgs, user, ... }:
{
  users.mutableUsers = true; # password is set by hand with `passwd`, never stored here
  users.users.${user} = {
    isNormalUser = true;
    shell = pkgs.zsh;
    # No "input": raw access to every keyboard and mouse is not needed.
    # Controllers reach Steam through uaccess (hardware.steam-hardware).
    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
      "audio"
      "kvm"
    ];
  };

  # /etc/nixos points to the repo checkout in the user's home
  systemd.tmpfiles.rules = [ "L+ /etc/nixos - - - - /home/${user}/nixos-config" ];
}
