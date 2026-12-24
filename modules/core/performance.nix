# System tuning, mostly following CachyOS' defaults (cachyos-settings).
# CPU vulnerability mitigations are intentionally left at the kernel default (on).
{ pkgs, ... }:
{
  # Compressed swap in RAM. Games and shader compilers spike memory usage; with
  # zstd most pages compress 3:1, so this is far cheaper than hitting the disk.
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 100; # CachyOS uses zram-size = ram
    priority = 100;
  };

  # madvise: only programs that ask for huge pages get them (no latency spikes
  # from khugepaged compacting memory behind a game's back).
  boot.kernelParams = [
    "transparent_hugepage=madvise"
    # Watchdogs fire periodic interrupts on every core and are useless in a guest.
    "nowatchdog"
    # zram is the swap; zswap in front of it compressed the same pages twice
    # and kept its own pool (~130 MB) on top
    "zswap.enabled=0"
  ];
  systemd.tmpfiles.rules = [
    # the host's CPU temperature, handed over from outside the VM (the
    # system popover reads cputemp here when there is no sensor of its own)
    "d /run/forge-host 0755 root root -"
    "w /sys/kernel/mm/transparent_hugepage/defrag - - - - defer+madvise"
    # Under memory pressure, keep pages used in the last second (the game's
    # working set) instead of evicting them: avoids stutter from thrashing.
    "w /sys/kernel/mm/lru_gen/min_ttl_ms - - - - 1000"
    # /tmp is in RAM: files left there unused for three days are removed
    # (test leftovers had grown to 900 MB)
    "q /tmp 1777 root root 3d"
  ];

  # The journal: at most 200 MB on disk and 50 MB in RAM (it had 435 MB and
  # kept much of it mapped).
  services.journald.settings.Journal = {
    SystemMaxUse = "200M";
    RuntimeMaxUse = "50M";
  };

  boot.kernelModules = [
    "tcp_bbr"
    # Kernel-side NT synchronisation primitives, used by Wine/Proton when present.
    "ntsync"
  ];

  boot.kernel.sysctl = {
    # Some games (and Proton) map far more regions than the default allows.
    "vm.max_map_count" = 2147483642;

    # Swap goes to zram, which is cheap: swap anonymous pages instead of
    # dropping page cache, and do not read ahead (no seek cost in RAM).
    "vm.swappiness" = 100;
    "vm.page-cluster" = 0;
    # the kernel's default: file and directory caches are given back as
    # readily as other cache (50 kept ~800 MB of btrfs inodes around)
    "vm.vfs_cache_pressure" = 100;

    # Write back dirty pages in smaller, earlier batches to avoid stalls.
    "vm.dirty_bytes" = 268435456; # 256 MiB
    "vm.dirty_background_bytes" = 67108864; # 64 MiB
    "vm.dirty_writeback_centisecs" = 1500;

    # BBR congestion control with the fq qdisc it is designed for.
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.core.netdev_max_backlog" = 4096;

    "kernel.nmi_watchdog" = 0;

    "fs.file-max" = 2097152;
    "kernel.printk" = "3 3 3 3"; # keep the console quiet
  };

  services.udev.extraRules = ''
    # Virtual disks: the hypervisor already schedules I/O, a second elevator in
    # the guest only adds latency.
    ACTION=="add|change", KERNEL=="sd[a-z]*|vd[a-z]*", ENV{DEVTYPE}=="disk", ATTR{queue/scheduler}="none"

    # Let Wine/Proton open the ntsync device as a normal user.
    KERNEL=="ntsync", MODE="0644"
  '';

  # Process priorities for known apps (games, compilers, audio...) with the
  # rule set maintained by CachyOS.
  services.ananicy = {
    enable = true;
    package = pkgs.ananicy-cpp;
    rulesProvider = pkgs.ananicy-rules-cachyos;
  };

  # Text-to-speech daemon: nothing here reads text aloud, but Electron apps
  # (Vesktop) start it on launch and it then stays up with its voice modules.
  services.speechd.enable = false;
}
