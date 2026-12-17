# CachyOS kernel + sched_ext.
#
# Variant: `linux-cachyos-bore-lto-x86_64-v3`
#   - bore:  BORE is CachyOS' default scheduler; it is the fallback whenever the
#            sched_ext scheduler below is not loaded (early boot, crash, stopped).
#   - lto:   built with Clang + ThinLTO, like CachyOS' own default kernel.
#   - v3:    x86-64-v3 (AVX2) is the highest level a Zen 3 CPU supports; v4 and
#            zen4 need AVX-512. The guest sees the host CPU model, so this is safe.
# All of the above are prebuilt in the kernel flake's binary cache.
{ inputs, pkgs, ... }:
{
  # `pinned` evaluates the kernels with the exact nixpkgs revision the cache was
  # built from; with `default` every nixpkgs bump would mean a local kernel build.
  nixpkgs.overlays = [ inputs.cachyos-kernel.overlays.pinned ];

  boot.kernelPackages = pkgs.cachyosKernels.linuxPackages-cachyos-bore-lto-x86_64-v3;

  # Binary cache for the kernels above. The flake's own nixConfig is ignored by
  # nixos-rebuild, so it has to be declared here. Apply this once before the
  # first switch to the CachyOS kernel to avoid building it from source.
  nix.settings = {
    substituters = [ "https://cache.lantian.pub/lantian" ];
    trusted-public-keys = [ "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ=" ];
  };

  # sched_ext: run scx_lavd (latency-criticality aware, designed for gaming)
  # through scx_loader, the same daemon CachyOS uses. `scxctl` can switch
  # schedulers or modes at runtime without a reboot.
  services.scx-loader = {
    enable = true;
    config = {
      default_sched = "scx_lavd";
      # Gaming = `--performance`: keep every core in use instead of packing work
      # onto few cores to save power. Power management is the hypervisor's job.
      default_mode = "Gaming";
    };
  };
}
