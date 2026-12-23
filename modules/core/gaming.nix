# Steam, Proton, GameMode, Gamescope and MangoHud.
{
  config,
  lib,
  pkgs,
  user,
  ...
}:
let
  cfg = config.forge.gaming;
in
{
  options.forge.gaming.enable =
    lib.mkEnableOption "the gaming stack (Steam, GameMode, Gamescope, MangoHud)"
    // {
      default = true;
    };

  config = lib.mkIf cfg.enable {
    programs.steam = {
      enable = true;
      # Translate X11 input to uinput so Steam Input works under Wayland.
      extest.enable = true;
      protontricks.enable = true;
      # Shows up in Steam as a selectable compatibility tool.
      extraCompatPackages = [ pkgs.proton-ge-bin ];
      # Big Picture as its own session in the display manager.
      gamescopeSession.enable = true;
      # Remote Play and LAN transfers stay closed; open them on purpose if needed.
      remotePlay.openFirewall = false;
      localNetworkGameTransfers.openFirewall = false;
    };

    programs.gamescope = {
      enable = true;
      # Lets gamescope raise its own scheduling priority.
      capSysNice = true;
    };

    programs.gamemode = {
      enable = true;
      # Wrap gamemoded with CAP_SYS_NICE so `renice` below actually applies.
      enableRenice = true;
      settings = {
        general = {
          renice = 10;
          softrealtime = "auto";
          inhibit_screensaver = 1;
        };
        # A game started through gamemode turns the desktop's game mode on
        # and off with it (forge-gamemode; a manual "on" is never undone).
        custom = {
          start = "/etc/profiles/per-user/${user}/bin/forge-gamemode auto-on";
          end = "/etc/profiles/per-user/${user}/bin/forge-gamemode auto-off";
        };
        # GPU tweaks are left off: on NVIDIA they need nvidia-settings on X11,
        # and the GPU index is ambiguous while a virtual display is also attached.
        # CPU governor changes are a no-op in a guest (no cpufreq driver).
      };
    };

    # Members of `gamemode` may run its helpers without a polkit prompt.
    users.users.${user}.extraGroups = [ "gamemode" ];

    environment.systemPackages = [ pkgs.mangohud ];

    # Libraries live on the games disk; Steam/Heroic/Lutris folders are created
    # from their own UIs. `d` also fixes ownership of the existing mount point.
    systemd.tmpfiles.rules = [ "d /games 0755 ${user} users -" ];
  };
}
