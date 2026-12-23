# Boot: systemd-boot, a quiet kernel and a Plymouth splash from the firmware
# logo to the login screen.
{ pkgs, ... }:

let
  # Plymouth's stock "spinner" theme rearranged: a white NixOS logo in the
  # middle of a black screen with the thin spinner below it, nothing else.
  # The spinner theme normally puts its watermark at the very bottom.
  plymouthTheme = pkgs.runCommand "plymouth-theme-forge" { } ''
    dir=$out/share/plymouth/themes/forge
    mkdir -p $dir
    cp ${pkgs.plymouth}/share/plymouth/themes/spinner/*.png $dir/
    cp ${pkgs.nixos-icons}/share/icons/hicolor/128x128/apps/nix-snowflake-white.png $dir/watermark.png
    cat > $dir/forge.plymouth <<THEME
    [Plymouth Theme]
    Name=Forge
    Description=NixOS logo with a spinner
    ModuleName=two-step

    [two-step]
    Font=Sans 12
    TitleFont=Sans 28
    ImageDir=$dir
    DialogHorizontalAlignment=.5
    DialogVerticalAlignment=.62
    TitleHorizontalAlignment=.5
    TitleVerticalAlignment=.382
    HorizontalAlignment=.5
    VerticalAlignment=.62
    WatermarkHorizontalAlignment=.5
    WatermarkVerticalAlignment=.45
    Transition=none
    TransitionDuration=0.0
    BackgroundStartColor=0x000000
    BackgroundEndColor=0x000000
    ProgressBarBackgroundColor=0x303030
    ProgressBarForegroundColor=0xffffff
    MessageBelowAnimation=true

    [boot-up]
    UseEndAnimation=false

    [shutdown]
    UseEndAnimation=false

    [reboot]
    UseEndAnimation=false
    THEME
  '';
in
{
  boot.loader = {
    systemd-boot = {
      enable = true;
      configurationLimit = 10; # last 10 generations stay bootable
      editor = false;
    };
    efi.canTouchEfiVariables = true;
    # Short, but long enough to pick an older generation with the arrow keys.
    timeout = 2;
  };
  boot.tmp.useTmpfs = true;

  boot.plymouth = {
    enable = true;
    theme = "forge";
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
