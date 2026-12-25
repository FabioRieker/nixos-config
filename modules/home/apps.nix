# Development apps. Everything here is per-user (home-manager); nothing needs
# a NixOS module: adb device access comes from systemd's uaccess rules.
{ lib, pkgs, ... }:

{
  home.packages = [
    pkgs.git
    # JetBrains merged Community and Ultimate into one IntelliJ IDEA in 2025.3:
    # the core is free, Ultimate features unlock with a licence or trial.
    # `idea-oss` is the source build of the old Community edition and lags behind.
    pkgs.intellij-idea
    # nixpkgs names the launcher `intellij-idea`; keep the classic `idea` too
    (pkgs.writeShellScriptBin "idea" ''exec ${lib.getExe pkgs.intellij-idea} "$@"'')

    pkgs.android-studio
    pkgs.android-tools # adb / fastboot for real devices

    # VS Code without the vendor telemetry, for courses and tutorials that use it.
    pkgs.vscodium
  ];
}
