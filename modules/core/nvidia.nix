# NVIDIA (RTX 3070, passed through to this guest).
#
# The GPU is only attached in some boots; the rest of the time the guest has a
# plain virtual display. Everything here is written so that a boot without the
# card stays clean: no module is loaded eagerly, and the Wayland variables that
# would break Mesa are only exported when the card is actually there.
{
  config,
  lib,
  pkgs,
  user,
  ...
}:
let
  # Display controllers (PCI class 0x03xxxx) from NVIDIA (vendor 0x10de).
  hasNvidia = pkgs.writeShellScript "has-nvidia-gpu" ''
    for dev in /sys/bus/pci/devices/*; do
      [ "$(cat "$dev/vendor")" = 0x10de ] || continue
      case "$(cat "$dev/class")" in 0x03*) exit 0 ;; esac
    done
    exit 1
  '';

  # Hyprland reads its environment from this file (sourced below). Variables
  # from the Hyprland wiki's NVIDIA page; GBM_BACKEND is no longer needed.
  gpuEnvFile = "/run/forge/hyprland-gpu.conf";
  writeGpuEnv = pkgs.writeShellScript "write-hyprland-gpu-env" ''
    mkdir -p "$(dirname ${gpuEnvFile})"
    if ${hasNvidia}; then
      cat > ${gpuEnvFile} <<'EOF'
    env = LIBVA_DRIVER_NAME,nvidia
    env = __GLX_VENDOR_LIBRARY_NAME,nvidia
    env = NVD_BACKEND,direct
    EOF
    else
      : > ${gpuEnvFile}
    fi
  '';
in
{
  # Selects the NVIDIA driver for Wayland too. `modesetting` stays as the X
  # fallback for the virtual display, should an X server ever be started.
  services.xserver.videoDrivers = [
    "nvidia"
    "modesetting"
  ];

  hardware.graphics = {
    enable = true;
    enable32Bit = true; # 32-bit games and Proton
  };

  hardware.nvidia = {
    branch = "production";
    # Open kernel modules: recommended by NVIDIA for Turing and newer (RTX 30xx).
    open = true;
    # Required by Wayland compositors; also sets nvidia-drm.fbdev=1 (driver >= 545).
    modesetting.enable = true;
    # Desktop card that never suspends: nothing to save across sleep.
    powerManagement.enable = false;
    nvidiaSettings = true;
    # VA-API through nvidia-vaapi-driver (video decode in browsers, mpv...).
    videoAcceleration = true;
  };

  # The NixOS module loads nvidia_uvm (and, with X, the display modules) via
  # systemd-modules-load, which fails on boots without the card. Drop them from
  # that list and load them from udev instead, only when the GPU shows up.
  environment.etc."modules-load.d/nixos.conf".source = lib.mkForce (
    pkgs.writeText "nixos.conf" (
      lib.concatMapStrings (m: "${m}\n") (
        lib.filter (m: !lib.hasPrefix "nvidia" m) config.boot.kernelModules
      )
    )
  );
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x03*", RUN{builtin}+="kmod load nvidia nvidia_modeset nvidia_drm nvidia_uvm"
  '';

  # Early KMS for the boot splash: the display modules go into the initrd and
  # the same udev match loads them there, so Plymouth draws on the NVIDIA card
  # from the start instead of on the firmware framebuffer that nvidia-drm
  # later replaces. Without the card nothing matches and nothing is loaded.
  # nvidia-drm.modeset/fbdev come from hardware.nvidia.modesetting (modprobe
  # options, which the initrd also carries).
  boot.initrd.availableKernelModules = [
    "nvidia"
    "nvidia_modeset"
    "nvidia_drm"
    "nvidia_uvm" # soft dependency of nvidia, loaded with it
  ];
  boot.initrd.services.udev.rules = ''
    ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x03*", RUN{builtin}+="kmod load nvidia nvidia_modeset nvidia_drm"
  '';

  # Do not zero every system-memory allocation the driver makes (it only
  # costs time), and take the interrupt lock per GPU instead of globally,
  # which smooths frame pacing. Both apply from the next boot.
  boot.extraModprobeConfig = ''
    options nvidia NVreg_InitializeSystemMemoryAllocations=0 NVreg_RegistryDwords="RMIntrLockingMode=1"
  '';

  systemd.services.hyprland-gpu-env = {
    description = "Pick Hyprland GPU environment for the attached graphics card";
    wantedBy = [ "multi-user.target" ];
    before = [ "display-manager.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = writeGpuEnv;
    };
  };

  home-manager.users.${user}.xdg.configFile."hypr/forge/gaming.conf".text = ''
    # Written at boot: NVIDIA variables when the card is attached, empty otherwise.
    source = ${gpuEnvFile}
  '';
}
