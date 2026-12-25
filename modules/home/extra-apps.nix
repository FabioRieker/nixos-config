{
  config,
  lib,
  pkgs,
  ...
}:
let
  moviesDir = "/mnt/movies";
  moviesLabel = "Movies (media server)";
in
{
  home.packages = [
    # Discord client with working Wayland screen sharing (via the desktop portal).
    pkgs.vesktop

    # Lutris with Wine and winetricks inside its FHS environment, so they do not
    # collide with any other Wine on the PATH.
    # Heroic: Epic, GOG and Amazon games, installed under /games/Heroic
    # (game-library.nix seeds its settings).
    pkgs.heroic

    # Installs and updates community Proton builds (GE-Proton) for Steam,
    # Lutris and Heroic, for games the stock Proton does not run well.
    pkgs.protonup-qt

    # Image editing.
    pkgs.gimp

    # Password manager app (rbw stays for the SUPER+SHIFT+B picker).
    pkgs.bitwarden-desktop

    (pkgs.lutris.override {
      extraPkgs = p: [
        p.wineWow64Packages.stagingFull
        p.winetricks
      ];
    })
  ];

  # OBS Studio. NVENC is used through the NVIDIA driver at runtime, no special
  # build needed. Plugins: per-app audio capture and Vulkan/OpenGL game capture.
  programs.obs-studio = {
    enable = true;
    plugins = with pkgs.obs-studio-plugins; [
      obs-pipewire-audio-capture
      obs-vkcapture
    ];
  };

  # --- RGB follows the HyDE theme -------------------------------------------
  # HyDE renders every wallbash template on each theme/wallpaper change. This one
  # writes the accent colour (RRGGBB) to ~/.cache/hyde/wallbash/forge-rgb.
  xdg.dataFile."wallbash/always/forge-rgb.dcol".text = ''
    ''${cacheDir}/wallbash/forge-rgb
    <wallbash_1xa6>
  '';

  # ...and this path unit reacts to that file and repaints the LEDs.
  systemd.user.paths.forge-rgb-sync = {
    Unit.Description = "Watch the HyDE accent colour";
    Path = {
      PathChanged = "${config.xdg.cacheHome}/hyde/wallbash/forge-rgb";
      Unit = "forge-rgb-sync.service";
    };
    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.services.forge-rgb-sync = {
    Unit = {
      Description = "Set RGB devices to the HyDE accent colour";
      StartLimitIntervalSec = 30;
      StartLimitBurst = 10;
    };
    Service = {
      Type = "oneshot";
      # forge-rgb-sync comes from the system profile (modules/core/rgb.nix).
      ExecStart = "/run/current-system/sw/bin/forge-rgb-sync";
    };
  };

  # --- Movies share bookmark -------------------------------------------------
  # Added once, without taking over the files (HyDE and the user keep editing
  # them): GTK file choosers read gtk-3.0/bookmarks, Dolphin reads user-places.
  home.activation.moviesBookmark = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    gtk="${config.xdg.configHome}/gtk-3.0/bookmarks"
    run mkdir -p "$(dirname "$gtk")"
    if ! grep -qs "^file://${moviesDir} " "$gtk"; then
      run sh -c 'echo "file://${moviesDir} ${moviesLabel}" >> "$1"' _ "$gtk"
    fi

    places="${config.xdg.dataHome}/user-places.xbel"
    if [ -f "$places" ] && ! grep -qs 'href="file://${moviesDir}"' "$places"; then
      run ${pkgs.gnused}/bin/sed -i 's|</xbel>|<bookmark href="file://${moviesDir}"><title>${moviesLabel}</title><info><metadata owner="http://freedesktop.org"><bookmark:icon name="folder-videos"/></metadata></info></bookmark>\n</xbel>|' "$places"
    fi
  '';
}
