# Boot: systemd-boot, a quiet kernel and a Plymouth splash from the firmware
# logo to the login screen.
{ pkgs, ... }:

let
  # The ElSeto logo gathering out of dust, then glowing until the login
  # screen (pkgs/forge-bootsplash, drawn by the screensaver at build time).
  # If the splash ever misbehaves: pick the previous generation in the boot
  # menu (it keeps the theme it had), or press Esc during boot for the text log.
  plymouthTheme = pkgs.callPackage ../../pkgs/forge-bootsplash {
    forge-screensaver = pkgs.callPackage ../../pkgs/forge-screensaver { };
  };
in
{
  boot.loader = {
    systemd-boot = {
      enable = true;
      configurationLimit = 5; # last 5 generations stay bootable
      editor = false;
    };
    efi.canTouchEfiVariables = true;
    # Short, but long enough to pick an older generation with the arrow keys.
    timeout = 2;
  };
  boot.tmp.useTmpfs = true;

  boot.plymouth = {
    enable = true;
    theme = "elseto";
    themePackages = [ plymouthTheme ];
  };

  # Quiet boot: no kernel or systemd chatter over the splash. Errors still
  # reach the journal, and Esc during boot switches Plymouth to the text log.
  boot.consoleLogLevel = 3;
  boot.kernelParams = [
    "quiet"
    "splash"
    "rd.udev.log_level=3"
    "udev.log_priority=3"
    "systemd.show_status=auto"
    "vt.global_cursor_default=0"
  ];
}
