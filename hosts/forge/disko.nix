# Two virtual disks: a small system disk and a big one for games.
let
  disk = n: "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi${toString n}";
  btrfsOpts = [
    "compress=zstd:1"
    "noatime"
    "discard=async"
  ];
in
{
  disko.devices.disk = {
    system = {
      type = "disk";
      device = disk 0;
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "umask=0077" ];
            };
          };
          root = {
            size = "100%";
            content = {
              type = "btrfs";
              extraArgs = [
                "-L"
                "nixos"
                "-f"
              ];
              subvolumes = {
                "@" = {
                  mountpoint = "/";
                  mountOptions = btrfsOpts;
                };
                "@home" = {
                  mountpoint = "/home";
                  mountOptions = btrfsOpts;
                };
                "@nix" = {
                  mountpoint = "/nix";
                  mountOptions = btrfsOpts;
                };
                "@log" = {
                  mountpoint = "/var/log";
                  mountOptions = btrfsOpts;
                };
              };
            };
          };
        };
      };
    };

    games = {
      type = "disk";
      device = disk 1;
      content = {
        type = "gpt";
        partitions.games = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            extraArgs = [
              "-L"
              "games"
            ];
            mountpoint = "/games";
            mountOptions = [ "noatime" ]; # trimmed weekly by fstrim.timer
          };
        };
      };
    };
  };
}
