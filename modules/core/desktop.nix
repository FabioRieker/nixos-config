# Graphical session: Hyprland started through UWSM, SDDM with autologin (its
# theme lives in login.nix), portals, fonts and the desktop plumbing that
# HyDE's scripts expect (dconf, gvfs, udisks, thumbnailers). The user-side
# HyDE setup lives in modules/home/hyde.nix.
{
  lib,
  pkgs,
  user,
  ...
}:

{
  programs.hyprland = {
    enable = true;
    withUWSM = true; # HyDE's session environment lives in ~/.config/uwsm
    xwayland.enable = true;
  };

  # The hyprland module already adds xdg-desktop-portal-hyprland; gtk covers
  # the file chooser and settings portals.
  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
  };

  services.displayManager = {
    sddm = {
      enable = true;
      wayland.enable = true;
      settings.Theme = {
        CursorTheme = "Bibata-Modern-Ice";
        CursorSize = 24;
      };
    };
    # The machine boots straight into the desktop; SDDM is only seen after
    # logging out.
    autoLogin = {
      enable = true;
      inherit user;
    };
    defaultSession = "hyprland-uwsm";
  };

  # Keyboard layout for the greeter; the console uses locale.nix and
  # Hyprland gets it from ~/.config/hypr/forge/desktop.lua.
  services.xserver.xkb.layout = "es";

  # hyprlock needs a PAM service; idle handling is HyDE's own hypridle setup.
  programs.hyprlock.enable = true;
  # the screensaver lock screen (forge-lock) checks the password the same way
  security.pam.services.forge-lock = { };
  # programs.hyprlock also enables a hypridle user service; HyDE already starts
  # its own (hyde-Hyprland-idle), and two daemons double every idle action.
  services.hypridle.enable = lib.mkForce false;

  # HyDE starts hyprpolkitagent itself (polkitkdeauth.sh, patched to find it).
  security.polkit.enable = true;

  # HyDE uses zsh; its dotfiles run compinit and set the prompt themselves.
  programs.zsh = {
    enable = true;
    enableGlobalCompInit = false;
    promptInit = "";
  };

  # Never sleep. The machine is a virtual machine that owns a passed-through
  # GPU: a suspended guest only wakes from the hypervisor, and the card may not
  # come back at all. Idle ends at a locked screen with the display off
  # (hypridle, see modules/home/hyde.nix), never at a suspend.
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowHybridSleep = "no";
    AllowSuspendThenHibernate = "no";
  };
  systemd.targets = {
    sleep.enable = false;
    suspend.enable = false;
    hibernate.enable = false;
    hybrid-sleep.enable = false;
  };
  services.logind.settings.Login = {
    IdleAction = "ignore";
    HandleSuspendKey = "ignore";
    HandleHibernateKey = "ignore";
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };

  programs.dconf.enable = true;
  services.gvfs.enable = true; # trash, mounts and network places in Dolphin
  services.udisks2.enable = true; # removable media for udiskie
  services.tumbler.enable = true; # thumbnails for GTK file choosers
  # Device batteries in the control centre: Bluetooth devices through upower,
  # USB headsets through headsetcontrol's udev rules.
  services.upower.enable = true;
  services.udev.packages = [ pkgs.headsetcontrol ];

  environment.sessionVariables.NIXOS_OZONE_WL = "1"; # Electron/Chromium on Wayland

  environment.systemPackages = [
    pkgs.bibata-cursors # HyDE's default cursor, also used by the greeter
    pkgs.ffmpegthumbnailer
  ];

  # Fonts HyDE's themes, waybar and rofi refer to by name.
  fonts = {
    packages = with pkgs; [
      cantarell-fonts
      nerd-fonts.jetbrains-mono
      nerd-fonts.caskaydia-cove
      nerd-fonts.mononoki
      nerd-fonts.symbols-only # one icon font for the bar, menus and notifications
      maple-mono.truetype-autohint
      noto-fonts
      noto-fonts-cjk-sans
      noto-fonts-color-emoji
    ];
    fontconfig.defaultFonts = {
      sansSerif = [ "Cantarell" ];
      monospace = [ "CaskaydiaCove Nerd Font Mono" ];
      emoji = [ "Noto Color Emoji" ];
    };
  };
}
