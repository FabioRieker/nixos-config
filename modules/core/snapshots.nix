{
  lib,
  pkgs,
  user,
  ...
}:
# Hourly btrfs snapshots of / and /home with snapper.
#
# NixOS generations already cover the system configuration (pick an older one in
# the boot menu); these snapshots cover *state*: /var/lib, dotfiles, documents.
#
# Browse and restore:
#   snapper -c home list                       # list snapshots
#   snapper -c home diff 41..42                # what changed between two
#   snapper -c home undochange 41..42 <file>   # put files back
#   ls /home/.snapshots/41/snapshot/           # or just copy from here
# btrfs-assistant offers the same as a GUI (Snapper tab -> Browse/Restore).
let
  timeline = {
    FSTYPE = "btrfs";
    TIMELINE_CREATE = true;
    TIMELINE_CLEANUP = true;
    TIMELINE_LIMIT_HOURLY = 10;
    TIMELINE_LIMIT_DAILY = 7;
    TIMELINE_LIMIT_WEEKLY = 4;
    TIMELINE_LIMIT_MONTHLY = 0;
    TIMELINE_LIMIT_QUARTERLY = 0;
    TIMELINE_LIMIT_YEARLY = 0;
  };
  configs = {
    root = timeline // {
      SUBVOLUME = "/";
    };
    home = timeline // {
      SUBVOLUME = "/home";
      # Wallpapers and videos churn a lot here: keep one week, not a month.
      TIMELINE_LIMIT_DAILY = 3;
      TIMELINE_LIMIT_WEEKLY = 1;
      ALLOW_USERS = [ user ]; # list/browse home snapshots without sudo
      SYNC_ACL = true;
    };
  };
in
{
  services.snapper = {
    snapshotInterval = "hourly";
    cleanupInterval = "1d";
    persistentTimer = true; # catch up after the machine was off
    inherit configs;
  };

  # snapper expects a `.snapshots` subvolume inside every configured subvolume;
  # create them once (nested subvolumes are not part of the parent's snapshots).
  systemd.services.snapper-subvolumes = {
    description = "Create .snapshots subvolumes for snapper";
    wantedBy = [ "multi-user.target" ];
    before = [
      "snapper-timeline.service"
      "snapper-cleanup.service"
    ];
    requiredBy = [
      "snapper-timeline.service"
      "snapper-cleanup.service"
    ];
    after = [ "local-fs.target" ];
    path = [ pkgs.btrfs-progs ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = lib.concatMapStrings (
      c:
      let
        dir = "${lib.removeSuffix "/" c.SUBVOLUME}/.snapshots";
      in
      ''
        if [ ! -d "${dir}" ]; then
          btrfs subvolume create "${dir}"
          chmod 0750 "${dir}"
        fi
      ''
    ) (lib.attrValues configs);
  };

  environment.systemPackages = [ pkgs.btrfs-assistant ];
}
