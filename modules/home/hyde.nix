# HyDE (github:HyDE-Project/HyDE) on NixOS.
#
# HyDE is a set of dotfiles plus scripts that rewrite those dotfiles at run
# time (wallbash recolours kitty, rofi, waybar, GTK, Qt... on every wallpaper
# or theme change). So instead of linking files from the store, this module:
#
#   1. builds a patched copy of HyDE (hyde/package.nix),
#   2. installs every program HyDE's scripts call,
#   3. on activation, copies HyDE's files into $HOME following HyDE's own
#      deployment manifests (hyde/deploy.py), imports the bundled themes and
#      generates the colour state, exactly like `install.sh -r` would.
#
# Files HyDE marks as user-owned are only copied when missing. Files HyDE
# owns are refreshed when the pinned HyDE revision changes. The revision in
# use is recorded in ~/.config/hyde/.installed-from.
{
  lib,
  pkgs,
  inputs,
  osConfig,
  ...
}:

let
  rev = inputs.hyde.rev or "unknown";
  # What was deployed: HyDE's revision plus the patched build, so a change to
  # the patches (hyde/package.nix) is deployed too, not only a new revision.
  deployId = "${rev} ${hyde}";

  # GObject typelibs for the scripts that use GLib/Gio, libnotify or
  # playerctl through introspection (Python gi and Lua lgi).
  typelibs = lib.makeSearchPath "lib/girepository-1.0" [
    pkgs.glib.out
    pkgs.gobject-introspection
    pkgs.libnotify
    pkgs.playerctl
  ];

  # GSettings schemas (org.gnome.desktop.interface...) for the scripts that set
  # GTK preferences through Gio. NixOS keeps schemas per package; without this
  # path Gio aborts ("No GSettings schemas are installed") and the script dumps
  # core on every theme change.
  schemas = "${pkgs.gsettings-desktop-schemas}/share/gsettings-schemas/${pkgs.gsettings-desktop-schemas.name}";

  # HyDE runs its Python helpers from ~/.local/state/hyde/python_env, a uv
  # venv. This store path stands in for it: same layout, same `activate`.
  hydePython =
    let
      env = pkgs.python3.withPackages (
        ps: with ps; [
          loguru
          pulsectl
          pygobject3
          pysensors
          pywayland
          requests
        ]
      );
    in
    pkgs.runCommand "hyde-python-env" { nativeBuildInputs = [ pkgs.makeBinaryWrapper ]; } ''
      mkdir -p $out/bin
      makeBinaryWrapper ${env}/bin/python3 $out/bin/python \
        --prefix GI_TYPELIB_PATH : ${typelibs} \
        --suffix XDG_DATA_DIRS : ${schemas}
      ln -s python $out/bin/python3
      cat > $out/bin/activate <<EOF
      # Sourced by hyde-shell like a venv activate script.
      export VIRTUAL_ENV=$out
      case ":\$PATH:" in *":$out/bin:"*) ;; *) export PATH="$out/bin:\$PATH" ;; esac
      EOF
    '';

  # Same idea for ~/.local/state/hyde/lua_env (a luarocks tree upstream).
  # Hyprland itself is linked against this Lua 5.5, so the C modules load in
  # the compositor too.
  hydeLua =
    let
      env = pkgs.lua5_5.withPackages (
        ps: with ps; [
          argparse
          dkjson
          lgi
          luafilesystem
          luasec
          luasocket
        ]
      );
    in
    pkgs.runCommand "hyde-lua-env" { nativeBuildInputs = [ pkgs.makeBinaryWrapper ]; } ''
      mkdir -p $out/bin
      ln -s ${env}/lib ${env}/share $out/
      makeBinaryWrapper ${env}/bin/lua $out/bin/lua \
        --prefix GI_TYPELIB_PATH : ${typelibs} \
        --suffix XDG_DATA_DIRS : ${schemas}
      ln -s ${env}/bin/luac $out/bin/luac
    '';

  hyq = pkgs.callPackage ./hyde/hyprquery.nix { };

  hyde = pkgs.callPackage ./hyde/package.nix {
    src = inputs.hyde;
    python = hydePython;
    lua = hydeLua;
    wrappedPrograms = [
      {
        name = "waybar";
        package = pkgs.waybar;
      }
      {
        name = "dunst";
        package = pkgs.dunst;
      }
      {
        name = "kitty";
        package = pkgs.kitty;
      }
      {
        name = "swaync";
        package = pkgs.swaynotificationcenter;
      }
    ];
  };

  # Themes imported on first activation (the first one is the default).
  # More can be added at run time with `hyde-shell theme.import`.
  themes = [
    {
      name = "Catppuccin Mocha";
      src = pkgs.fetchFromGitHub {
        owner = "HyDE-Project";
        repo = "hyde-themes";
        rev = "415d22a6bb6348a6d09c11307be54c592fb15138"; # branch Catppuccin-Mocha
        hash = "sha256-GoXRPYUFdrw6P8OeOsSiFDC9FhaEyo1+lvta0FCJoPY=";
      };
    }
    {
      name = "Tokyo Night";
      src = pkgs.fetchFromGitHub {
        owner = "HyDE-Project";
        repo = "hyde-themes";
        rev = "4c4bda0ce67385fe865dc42be75b8931608793c6"; # branch Tokyo-Night
        hash = "sha256-ntM6cfHI4BBiFkp1ylqDjZxAqefV4x/rG0A6gqD1jR4=";
      };
    }
  ];

  # Which of HyDE's manifests to deploy: the "core" and "extra" groups of its
  # installer plus the zsh shell group (see Scripts/dots-groups).
  dots = [
    # core
    "hyde"
    "hyprland"
    "wallbash"
    "waybar"
    "rofi"
    "dunst"
    "wlogout"
    "archives"
    # extra
    "electron"
    "baloofilerc"
    "dolphin"
    "kitty"
    "hyprlock"
    "hypridle"
    "hyprsunset"
    "fastfetch"
    "swaync-config"
    # shell
    "zsh"
  ];

  # Seed for ~/.config/hyde/config.toml (HyDE's documented settings file);
  # see step 3c of the activation script.
  hydeConfig = (pkgs.formats.toml { }).generate "hyde-config.toml" {
    "$schema" =
      "https://raw.githubusercontent.com/HyDE-Project/HyDE/refs/heads/master/Configs/.local/share/hyde/schema/config.toml.json";
    # Launcher with a visible search field (hyde/forge-launcher.rasi).
    rofi = {
      font = "Cantarell";
      # a step over plain 1x, like the rest of the desktop's text
      scale = 12;
      # The launcher style is not pinned here, so SUPER+SHIFT+A can change
      # it; forge-launcher is the default through HyDE's state (step 3g).
      launch = {
        scale = 12;
      };
    };
    # Bar text and icons sized for the screen at scale 1 (about 10 % over
    # plain 1x, like the rest of the desktop's text).
    waybar = {
      scale = 14;
      icon_size = 18;
    };
    notification = {
      font = "Cantarell";
      font_size = 11;
      position = "top-right";
    };
  };

  manifests = map (d: "${hyde}/Scripts/dots/${d}.toml") dots;

  # Everything HyDE's scripts call, from Scripts/pkg_core.lst and
  # pkg_extra.lst mapped to nixpkgs. Left out on purpose:
  #   pipewire/wireplumber, bluez/blueman  -> audio and bluetooth modules
  #   firefox, code, vim, steam, gamemode  -> apps and gaming modules
  #   sddm, hyprland, uwsm, portals        -> modules/core/desktop.nix
  #   pacman-contrib, uv                   -> Arch/venv tooling, replaced by nix
  #   swayosd-git, spotify, spicetify, ddcui -> optional extras (AUR or unneeded)
  runtimePackages = with pkgs; [
    # session
    networkmanagerapplet
    pavucontrol
    pamixer
    brightnessctl
    playerctl
    udiskie
    # window manager companions
    # no dunst: its D-Bus service would race swaync for the notifications name
    swaynotificationcenter
    rofi
    waybar
    awww
    hyprlock
    hypridle
    hyprsunset
    hyprpicker
    hyprpolkitagent
    wlogout
    grim
    slurp
    satty
    grimblast
    cliphist
    wl-clipboard
    wl-clip-persist
    wf-recorder
    app2unit
    xdg-terminal-exec
    xdg-user-dirs
    xdg-utils
    hyq
    xrdb # Xft.dpi for X11 apps (hyde/forge-desktop.lua)
    # HyDE's session setup refuses to start without luarocks on PATH; the Lua
    # modules themselves come from nix (hydeLua above).
    lua5_5.pkgs.luarocks
    # script dependencies
    bc
    gettext # envsubst: the session menu and dunst templates are rendered with it
    fd
    ffmpeg
    file
    gawk
    glib # gsettings
    dconf
    imagemagick
    jq
    kmod
    libnotify
    parallel
    pciutils
    procps
    psmisc
    socat
    unzip
    util-linux
    which
    wtype
    cava
    wttrbar
    # theming
    nwg-look
    nwg-displays
    libsForQt5.qt5ct
    kdePackages.qt6ct
    libsForQt5.qtstyleplugin-kvantum
    kdePackages.qtstyleplugin-kvantum
    qt5.qtwayland
    kdePackages.qtwayland
    bibata-cursors # default cursor of HyDE's themes
    # applications HyDE binds to keys
    kitty
    kdePackages.dolphin
    kdePackages.ark
    # image viewer and PDF reader: KDE apps like Dolphin, so they take the
    # same wallbash colours (kdeglobals) and share its libraries
    kdePackages.gwenview
    kdePackages.okular
    kdePackages.kde-cli-tools
    kdePackages.kconfig # kwriteconfig6, used to theme Dolphin and Qt apps
    kdePackages.ffmpegthumbs
    kdePackages.qtimageformats
    kdePackages.kimageformats
  ];

  # Activation runs with a minimal PATH; HyDE's scripts need all of the above.
  # hyprctl is needed too: theme.patch.sh skips theme files for programs it
  # cannot find, and checks for Hyprland that way.
  activationPath = lib.makeBinPath (
    runtimePackages
    ++ [
      hydeLua
      osConfig.programs.hyprland.package
    ]
    ++ (with pkgs; [
      # git and curl are used to import themes; other modules install the
      # user's own (possibly different) builds, so they are only added here.
      git
      curl
      bash
      coreutils
      findutils
      procps # pgrep/pkill, used to find running programs
      systemd # systemctl --user, used to restart waybar
      gnugrep
      gnused
      gnutar
      gzip
      xz
    ])
  );

  links = {
    grimblast = "${pkgs.grimblast}/bin/grimblast";
    xdg-terminal-exec = "${pkgs.xdg-terminal-exec}/bin/xdg-terminal-exec";
    app2unit = "${pkgs.app2unit}/bin/app2unit";
  };

  # Same steps as HyDE's restore_thm.sh, from the pinned sources above.
  importThemes = lib.concatImapStringsSep "\n" (i: theme: ''
    theme_dir="$XDG_CONFIG_HOME/hyde/themes/${theme.name}"
    if [ ! -d "$theme_dir" ]; then
      mkdir -p "$theme_dir"
      echo ${toString i} > "$theme_dir/.sort"
      work=$(mktemp -d)
      cp -r --no-preserve=mode ${theme.src}/. "$work/"
      if "$HOME/.local/lib/hyde/theme.patch.sh" "${theme.name}" "$work" --skipcaching false \
        >>"$log_dir/theme-import.log" 2>&1; then
        regenerate=1
      else
        echo "hyde: could not import theme '${theme.name}', see $log_dir/theme-import.log" >&2
        rm -rf "$theme_dir"
        failed=1
      fi
      rm -rf "$work"
    fi
  '') themes;
  # Clamps the wallbash panel colours to a readable range; run by the waybar
  # and rofi wallbash templates (see hyde/package.nix).
  forgeContrast = pkgs.writers.writePython3Bin "forge-contrast" {
    flakeIgnore = [
      "E501"
      "E203"
      "E741"
    ];
  } (builtins.readFile ./desktop/forge-contrast.py);

  # SUPER+SHIFT+W: categories, favourites, animated wallpapers and settings
  # (GTK 4, Rust); see pkgs/forge-wallpicker.
  forgeWallpicker = pkgs.callPackage ../../pkgs/forge-wallpicker { };
  # The bar's popovers (sound, network, Bluetooth, calendar); see desktop/eww.
  forgePop = pkgs.writeShellScriptBin "forge-pop" ''
    PATH="${
      lib.makeBinPath (
        with pkgs;
        [
          coreutils
          gnugrep
          gawk
          jq
          pulseaudio
          bluez
          networkmanager
          util-linux
          iproute2
          eww
          swaynotificationcenter
        ]
      )
    }:$PATH"
    ${builtins.readFile ./desktop/forge-pop.sh}
  '';
  # The bar's mini-player (MPRIS); see desktop/forge-media.sh.
  forgeMedia = pkgs.writeShellScriptBin "forge-media" ''
    PATH="${
      lib.makeBinPath (
        with pkgs;
        [
          coreutils
          gnused
          jq
          playerctl
          imagemagick
          curl
          eww
        ]
      )
    }:$PATH"
    ${builtins.readFile ./desktop/forge-media.sh}
  '';
  # The bar's status modules and their popovers; see desktop/forge-status.sh.
  forgeStatus = pkgs.writeShellScriptBin "forge-status" ''
    PATH="${
      lib.makeBinPath (
        with pkgs;
        [
          coreutils
          gawk
          gnugrep
          jq
          curl
          procps
          findutils
          iproute2
          eww
          python3
          upower
          headsetcontrol
          systemd
        ]
      )
    }:$PATH"
    ${builtins.readFile ./desktop/forge-status.sh}
  '';

  # Clipboard history in the launcher style; see desktop/forge-clip.sh.
  forgeClip = pkgs.writeShellScriptBin "forge-clip" ''
    PATH="${
      lib.makeBinPath (
        with pkgs;
        [
          coreutils
          procps
          gnugrep
          gnused
          cliphist
          wl-clipboard
          imagemagick
          libnotify
        ]
      )
    }:$PATH"
    ${builtins.readFile ./desktop/forge-clip.sh}
  '';

  # The rest of the desktop's small tools (desktop/*.sh); each one says what
  # it does at the top.
  # The dock and the on-screen indicators read their style sheet again on
  # SIGHUP, so new wallpaper colours need no restart (a restarted dock showed
  # itself and slid away again).
  forgeDock = pkgs.nwg-dock-hyprland.overrideAttrs (o: {
    patches = (o.patches or [ ]) ++ [ ./desktop/dock/css-reload.patch ];
  });
  forgeOsd = pkgs.swayosd.overrideAttrs (o: {
    patches = (o.patches or [ ]) ++ [ ./desktop/osd/css-reload.patch ];
  });
  forgeTool =
    name: deps:
    pkgs.writeShellScriptBin name ''
      PATH="${lib.makeBinPath deps}:$PATH"
      ${builtins.readFile (./desktop + "/${name}.sh")}
    '';
  forgeUpdates = forgeTool "forge-updates" (
    with pkgs;
    [
      git
      jq
      coreutils
      gawk
      procps
    ]
  );
  forgeTools = with pkgs; [
    (forgeTool "forge-raise" [ jq ])
    (forgeTool "forge-quit" [
      jq
      gawk
      gnugrep
      gnused
      coreutils
    ])
    (forgeTool "forge-dropterm" [
      jq
      coreutils
    ])
    (forgeTool "forge-shot" [
      grim
      slurp
      satty
      wl-clipboard
      wf-recorder
      ffmpeg
      libnotify
      xdg-user-dirs
      procps
      coreutils
      glib
      xdg-utils
    ])
    (forgeTool "forge-gamemode" [
      jq
      socat
      util-linux
      procps
      swaynotificationcenter
      eww
      mangohud
    ])
    (forgeTool "forge-focus" [
      coreutils
      procps
      swaynotificationcenter
      libnotify
      eww
      pipewire
      systemd
    ])
    (
      let
        py = python3.withPackages (p: [ p.pygobject3 ]);
        gi = [
          gtk4
          gtk4-layer-shell
          glib.out
          gobject-introspection
          pango.out
          gdk-pixbuf
          graphene
          harfbuzz
        ];
      in
      pkgs.writeShellScriptBin "forge-spotlight" ''
        export GI_TYPELIB_PATH="${lib.makeSearchPath "lib/girepository-1.0" gi}''${GI_TYPELIB_PATH:+:$GI_TYPELIB_PATH}"
        export LD_PRELOAD="${gtk4-layer-shell}/lib/libgtk4-layer-shell.so"
        export PATH="${
          lib.makeBinPath [
            fd
            gnused
            coreutils
            libqalculate
            wl-clipboard
            xdg-utils
            libnotify
            glib.bin # gio launch: apps start in a scope of their own
            systemd
          ]
        }:$PATH"
        # wake the resident copy (started at login) instead of starting Python
        if [ "''${1:-}" != --preload ] && ${pkgs.glib}/bin/gdbus call --session --dest org.forge.spotlight \
          --object-path /org/forge/spotlight --method org.freedesktop.Application.Activate '{}' >/dev/null 2>&1; then
          exit 0
        fi
        exec ${py}/bin/python3 ${./desktop/forge-spotlight.py} "$@"
      ''
    )
    (forgeTool "forge-crossfade" [
      grim
      jq
      procps
      util-linux
      coreutils
    ])
    (
      let
        py = python3.withPackages (p: [
          p.pygobject3
          p.pycairo
        ]);
        gi = [
          gtk4
          gtk4-layer-shell
          glib.out
          gobject-introspection
          pango.out
          gdk-pixbuf
          graphene
          harfbuzz
        ];
      in
      pkgs.writeShellScriptBin "forge-crossfade-view" ''
        export GI_TYPELIB_PATH="${lib.makeSearchPath "lib/girepository-1.0" gi}''${GI_TYPELIB_PATH:+:$GI_TYPELIB_PATH}"
        export LD_PRELOAD="${gtk4-layer-shell}/lib/libgtk4-layer-shell.so"
        exec ${py}/bin/python3 ${./desktop/forge-crossfade.py} "$@"
      ''
    )
    (forgeTool "forge-games" [
      gnugrep
      findutils
      jq
      curl
      imagemagick
      libnotify
      procps
      xdg-utils
    ])
    (forgeTool "forge-eq" [
      pulseaudio
      pipewire
      systemd
      coreutils
      gnugrep
    ])
    forgeUpdates
    (forgeTool "forge-dock" [
      forgeDock
      systemd
      coreutils
    ])
    (forgeTool "forge-osd" [
      forgeOsd
      systemd
      coreutils
    ])
    (forgeTool "forge-settings" [ procps ])
    (forgeTool "forge-lockmedia" [
      playerctl
      imagemagick
      curl
      fontconfig
      coreutils
      gnused
    ])
    (forgeTool "forge-wallsettings" [
      gawk
      gnused
      gnugrep
      coreutils
    ])
    (forgeTool "forge-slideshow" [
      findutils
      jq
      procps
      coreutils
      gnugrep
    ])
    (forgeTool "forge-wallscale" [
      findutils
      jq
      coreutils
      gnugrep
      imagemagick
    ])
    (forgeTool "forge-wallapply" [
      mpvpaper
      jq
      procps
      coreutils
      gawk
      gnused
      ffmpeg
      systemd
      util-linux
    ])
    # the spectrum that dances with the music (cava; desktop/forge-visualizer.sh)
    # rebuild/update in a terminal: logo, nh, and a summary in Spanish
    # (desktop/forge-rebuild.sh; the shell functions in shell/zshrc.zsh)
    (forgeTool "forge-rebuild" [
      nh
      nvd
      util-linux
      coreutils
      gawk
      gnugrep
      gnused
      ncurses
    ])
    # the first-login-of-the-day card (desktop/forge-buenosdias.sh)
    (forgeTool "forge-buenosdias" [
      curl
      jq
      coreutils
      gnused
      gnugrep
      gawk
      imagemagick
      kitty
    ])
    (forgeTool "forge-visualizer" [
      cava
      gawk
      pulseaudio
      jq
      procps
      coreutils
      eww
    ])
    (forgeTool "forge-wallpause" [
      jq
      socat
      procps
      coreutils
      util-linux
      gnused
    ])
    (forgeTool "forge-wallpaths" [
      findutils
      coreutils
      gnugrep
      gawk
    ])
    (forgeTool "forge-session" [
      jq
      coreutils
      gnused
      gnugrep
      gtk3
    ])
    (forgeTool "forge-switcher" [
      hyprshell
      coreutils
      gnused
    ])
    (forgeTool "forge-alerts" [
      ntfy-sh
      libnotify
    ])
    (forgeTool "forge-ocr" [
      slurp
      grim
      (tesseract.override {
        enableLanguages = [
          "eng"
          "spa"
        ];
      })
      wl-clipboard
      libnotify
      gnused
      coreutils
    ])
    (forgeTool "forge-sound" [
      pipewire
      swaynotificationcenter
      systemd
      coreutils
    ])
    (pkgs.writers.writePython3Bin "forge-calendar" {
      flakeIgnore = [
        "E501"
        "E741"
      ];
    } (builtins.readFile ./desktop/forge-calendar.py))
    sound-theme-freedesktop
    (pkgs.writers.writePython3Bin "forge-corners" {
      flakeIgnore = [ "E501" ];
    } (builtins.readFile ./desktop/forge-corners.py))
  ];
in
{
  home.packages =
    runtimePackages
    ++ [
      # Some scripts call `lua` directly and need these modules (lfs, dkjson...).
      (lib.hiPrio hydeLua)
      # hyde-shell is copied to ~/.local/bin; this makes it reachable from any
      # PATH (systemd units, non-login shells, scripts started by other tools).
      (pkgs.writeShellScriptBin "hyde-shell" ''
        exec "$HOME/.local/bin/hyde-shell" "$@"
      '')
      forgeContrast
      forgeWallpicker
      forgePop
      forgeMedia
      forgeStatus
      forgeClip
    ]
    ++ forgeTools
    ++ [
      pkgs.eww
    ];

  home.sessionPath = [ "$HOME/.local/bin" ];

  # Loader for ~/.config/hypr/forge/*.{lua,conf}; see hyde/forge-hook.lua.
  xdg.configFile."hypr/forge.lua".source = ./hyde/forge-hook.lua;

  # Hyprland settings owned by this module (monitor, scaling, geometry, binds).
  # Other modules add their own files next to it.
  xdg.configFile."hypr/forge/desktop.lua".source = ./hyde/forge-desktop.lua;
  xdg.configFile."hypr/forge/recolor.lua".source = ./hyde/forge-recolor.lua;
  xdg.configFile."hypr/forge/buenosdias.lua".source = ./hyde/forge-buenosdias.lua;

  # Animation preset, listed in HyDE's animation menu and selected on the
  # first activation (see below).
  xdg.configFile."hypr/lua/animations/forge-motion.lua".source = ./hyde/forge-motion.lua;

  # Application launcher (SUPER+A) with a visible search field; most of
  # HyDE's own launcher styles hide what is being typed.
  xdg.configFile."rofi/themes/forge-launcher.rasi".source = ./hyde/forge-launcher.rasi;
  xdg.configFile."rofi/themes/forge-wallgrid.rasi".source = ./hyde/forge-wallgrid.rasi;

  # Bar popovers. colors.scss next to these is written by the wallbash hook.
  xdg.configFile."eww/eww.yuck".source = ./desktop/eww/eww.yuck;
  xdg.configFile."eww/eww.scss".source = ./desktop/eww/eww.scss;

  # The server dot reads ~/.config/forge/services.toml, which is private and
  # written by hand; this is only the format.
  xdg.configFile."forge/services.example.toml".source = ./desktop/services.example.toml;

  # Network and Bluetooth live in the bar's own modules and popovers; their
  # applets would only add coloured tray icons. Both still run on demand.
  xdg.configFile."autostart/nm-applet.desktop".text =
    "[Desktop Entry]\nType=Application\nName=nm-applet\nHidden=true\n";
  xdg.configFile."autostart/blueman.desktop".text =
    "[Desktop Entry]\nType=Application\nName=blueman\nHidden=true\n";
  # blueman-applet stays (it answers pairing requests) but without a tray icon.
  # Text about 10 % over plain 1x in GTK apps, and the matching pointer size
  # (the screen runs at scale 1, see hyde/forge-desktop.lua).
  dconf.settings."org/gnome/desktop/interface" = {
    text-scaling-factor = 1.1;
    cursor-size = 28;
  };
  dconf.settings."org/blueman/general".plugin-list = [
    "!StatusIcon"
    "!StatusNotifierItem"
    "!ShowConnected"
  ];

  # Tray icons follow the bar colour: the bar asks for symbolic icons, and
  # OBS, which sends only a coloured picture, is mapped to this one
  # (forge.jsonc, tray icons).
  xdg.dataFile."icons/hicolor/scalable/status/obs-tray-symbolic.svg".source =
    ./desktop/icons/obs-tray-symbolic.svg;
  # An app once wrote an icon cache into the user's hicolor folder; GTK trusts
  # it and so never sees the icons added here (the tray kept Vesktop's own
  # coloured picture). Without the cache GTK reads the folder itself.
  home.activation.forgeIconCache = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    rm -f "$HOME/.local/share/icons/hicolor/icon-theme.cache"
  '';
  # Vesktop draws a coloured pixmap with no icon name; this one-colour chat
  # bubble replaces it (forge.jsonc tray icons, by the item id)
  xdg.dataFile."icons/hicolor/scalable/status/vesktop-tray-symbolic.svg".source =
    ./desktop/icons/vesktop-tray-symbolic.svg;

  # Notifications look (copied into swaync's folder by hyde/package.nix) and
  # the dock's.
  xdg.configFile."nwg-dock-hyprland/style.css".source = ./desktop/dock/style.css;
  xdg.configFile."swayosd/style.css".source = ./desktop/osd/style.css;
  xdg.configFile."forge/hyprshell/config.toml".source = ./desktop/switcher/config.toml;
  xdg.configFile."forge/hyprshell/styles.css".source = ./desktop/switcher/styles.css;

  # ALT+TAB switcher and overview (hyprshell). One service; a failure waits
  # and gives up after a few tries instead of looping.
  systemd.user.services.forge-switcher = {
    Unit = {
      Description = "Window switcher";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      StartLimitIntervalSec = 300;
      StartLimitBurst = 3;
    };
    Service = {
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-switcher run";
      Restart = "on-failure";
      RestartSec = 15;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Server alerts from ntfy; nothing to do (and no error) until the private
  # ~/.config/forge/ntfy.env exists (forge/ntfy.example.env shows the keys).
  xdg.configFile."forge/ntfy.example.env".source = ./desktop/ntfy.example.env;
  xdg.configFile."forge/calendar.example.env".source = ./desktop/calendar.example.env;
  systemd.user.services.forge-alerts = {
    Unit = {
      Description = "Server alerts";
      After = [
        "graphical-session.target"
        "network-online.target"
      ];
      PartOf = [ "graphical-session.target" ];
      StartLimitIntervalSec = 600;
      StartLimitBurst = 5;
    };
    Service = {
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-alerts run";
      Restart = "on-failure";
      RestartSec = 60;
      Environment = [ "PATH=/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin" ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Calendar events for the clock popover, every 15 minutes (private iCal
  # address in ~/.config/forge/calendar.env).
  systemd.user.services.forge-calendar = {
    Unit.Description = "Calendar events";
    Service = {
      Type = "oneshot";
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-calendar";
    };
  };
  systemd.user.timers.forge-calendar = {
    Unit.Description = "Calendar events";
    Timer = {
      OnActiveSec = "1min";
      OnUnitActiveSec = "15min";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # A soft sound when a USB device is plugged in or out (forge-sound).
  systemd.user.services.forge-sound-watch = {
    Unit = {
      Description = "Plug and unplug sounds";
      PartOf = [ "graphical-session.target" ];
      StartLimitIntervalSec = 300;
      StartLimitBurst = 5;
    };
    Service = {
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-sound watch";
      Restart = "on-failure";
      RestartSec = 10;
      Environment = [ "PATH=/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin" ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Hot corners (forge-corners): top-left shows every window, bottom-right
  # locks; off with the control centre switch.
  # An animated wallpaper plays again after login (forge-wallapply).
  systemd.user.services.forge-wallanim = {
    Unit = {
      Description = "Animated wallpaper";
      PartOf = [ "graphical-session.target" ];
      After = [
        "graphical-session.target"
        "hyde-Hyprland-wallpaper.service"
      ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-wallapply --restore";
      Environment = [ "PATH=/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin" ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # SUPER+Space search kept loaded, so it opens at once (Python and GTK
  # take ~0.6 s to start)
  # The notification daemon draws its cards with cairo: they look the same,
  # and GTK no longer loads the Vulkan drivers into it (110 MB -> 50 MB).
  xdg.configFile."systemd/user/swaync.service.d/forge-renderer.conf".text = ''
    [Service]
    Environment=GSK_RENDERER=cairo
  '';

  systemd.user.services.forge-spotlight = {
    Unit = {
      Description = "Search panel, kept ready";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
      StartLimitIntervalSec = 300;
      StartLimitBurst = 5;
    };
    Service = {
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-spotlight --preload";
      Restart = "on-failure";
      RestartSec = 3;
      Environment = [
        "PATH=/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin"
        # drawn with cairo: GTK does not load the Vulkan drivers (~60 MB)
        "GSK_RENDERER=cairo"
      ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  systemd.user.services.forge-corners = {
    Unit = {
      Description = "Hot corners";
      PartOf = [ "graphical-session.target" ];
      StartLimitIntervalSec = 300;
      StartLimitBurst = 5;
      After = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-corners";
      Restart = "on-failure";
      RestartSec = 3;
      Environment = [ "PATH=/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin" ];
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # Wallpaper slideshow (forge-slideshow decides whether it is time, using
  # the wallpaper settings) and the list of open apps for "Reopen apps".
  systemd.user.services.forge-slideshow = {
    Unit.Description = "Wallpaper slideshow";
    Service = {
      Type = "oneshot";
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-slideshow";
    };
  };
  systemd.user.timers.forge-slideshow = {
    Unit.Description = "Wallpaper slideshow";
    Timer = {
      OnActiveSec = "2min";
      OnUnitActiveSec = "5min";
    };
    Install.WantedBy = [ "timers.target" ];
  };
  # Launcher entries that only duplicate KDE Connect's main app.
  xdg.dataFile."applications/org.kde.kdeconnect.nonplasma.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=KDE Connect Indicator
    NoDisplay=true
  '';
  xdg.dataFile."applications/org.kde.kdeconnect.sms.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=KDE Connect SMS
    NoDisplay=true
  '';

  # Study mode's clock (forge-focus tick): switches work and rest, chimes.
  systemd.user.services.forge-focus-timer = {
    Unit.Description = "Study mode timer";
    Service = {
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-focus tick";
      Environment = [ "PATH=/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin" ];
    };
  };
  xdg.configFile."forge/focus-block.example.txt".source = ./desktop/focus-block.example.txt;

  # Screen-sized copies of every wallpaper (forge-wallscale), made at idle
  # priority after login, once a day and whenever a folder is added to
  # ~/Pictures/Wallpapers, so a new wallpaper is ready the first time it is
  # picked. HyDE's list of wallpaper folders is brought up to date first
  # (forge-wallpaths), so a new folder joins next/previous and the slideshow.
  systemd.user.services.forge-wallscale = {
    Unit.Description = "Screen-sized copies of the wallpapers";
    Service = {
      Type = "oneshot";
      ExecStartPre = "-/etc/profiles/per-user/%u/bin/forge-wallpaths";
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-wallscale all";
      Nice = 19;
      IOSchedulingClass = "idle";
      CPUWeight = 10;
    };
  };
  systemd.user.timers.forge-wallscale = {
    Unit.Description = "Screen-sized copies of the wallpapers";
    Timer = {
      OnActiveSec = "3min";
      OnUnitActiveSec = "1d";
    };
    Install.WantedBy = [ "timers.target" ];
  };
  systemd.user.paths.forge-wallscale = {
    Unit.Description = "New wallpaper folders";
    Path.PathChanged = "%h/Pictures/Wallpapers";
    Install.WantedBy = [ "paths.target" ];
  };
  systemd.user.services.forge-session = {
    Unit.Description = "Remember the open apps";
    Service = {
      Type = "oneshot";
      ExecStart = "/etc/profiles/per-user/%u/bin/forge-session save";
    };
  };
  systemd.user.timers.forge-session = {
    Unit.Description = "Remember the open apps";
    Timer = {
      OnActiveSec = "3min";
      OnUnitActiveSec = "2min";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # Nightly look for newer flake inputs (forge-updates); the bar shows an
  # icon only when there are some.
  systemd.user.services.forge-updates = {
    Unit.Description = "Look for newer flake inputs";
    Service = {
      Type = "oneshot";
      ExecStart = "${forgeUpdates}/bin/forge-updates check";
    };
  };
  systemd.user.timers.forge-updates = {
    Unit.Description = "Look for newer flake inputs every night";
    Timer = {
      OnCalendar = "*-*-* 03:30:00";
      Persistent = true;
      RandomizedDelaySec = "20m";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # Default bar: floating pills, workspace dots, the window title as a
  # centred notch (listed with HyDE's own layouts, so it stays switchable).
  xdg.configFile."waybar/layouts/forge.jsonc".source = ./hyde/waybar/forge.jsonc;
  xdg.configFile."waybar/styles/forge.css".source = ./hyde/waybar/forge.css;

  # SUPER+E and "open folder" go to Dolphin, never to whichever app last
  # claimed inode/directory (an IDE did). Pictures and documents below.
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "inode/directory" = "org.kde.dolphin.desktop";
      "application/x-directory" = "org.kde.dolphin.desktop";
    }
    # pictures open in Gwenview, documents in Okular (both follow the
    # wallpaper colours through kdeglobals, as Dolphin does)
    // lib.genAttrs [
      "image/png"
      "image/jpeg"
      "image/gif"
      "image/webp"
      "image/bmp"
      "image/tiff"
      "image/svg+xml"
      "image/avif"
      "image/heif"
      "image/jxl"
      "image/x-icon"
    ] (_: "org.kde.gwenview.desktop")
    // lib.genAttrs [
      "application/pdf"
      "application/epub+zip"
      "image/vnd.djvu"
      "application/postscript"
    ] (_: "org.kde.okular.desktop");
  };

  home.activation.hyde = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [[ -v DRY_RUN ]]; then
      echo "hyde: would deploy HyDE ${rev}"
    else
      (
        export PATH="${activationPath}:$HOME/.local/lib/hyde:$HOME/.local/bin:$PATH"
        export XDG_CONFIG_HOME="''${XDG_CONFIG_HOME:-$HOME/.config}"
        export XDG_DATA_HOME="''${XDG_DATA_HOME:-$HOME/.local/share}"
        export XDG_STATE_HOME="''${XDG_STATE_HOME:-$HOME/.local/state}"
        export XDG_CACHE_HOME="''${XDG_CACHE_HOME:-$HOME/.cache}"
        export HYPRLAND_CONFIG="$XDG_DATA_HOME/hypr/hyde.lua"
        # HyDE names its session units after this (hyde-Hyprland-bar.service);
        # unset, a theme refresh started a second bar as hyde-unknown-bar.
        export XDG_SESSION_DESKTOP="''${XDG_SESSION_DESKTOP:-Hyprland}"
        # At boot this runs before the user's session exists, so there is no
        # /run/user/<uid> yet; HyDE's scripts only keep locks and caches there.
        if [ ! -w "''${XDG_RUNTIME_DIR:-/nonexistent}" ]; then
          export XDG_RUNTIME_DIR="$(mktemp -d)"
          trap 'rm -rf "$XDG_RUNTIME_DIR"' EXIT
        fi
        log_dir="$XDG_CACHE_HOME/hyde/logs"
        mkdir -p "$log_dir" "$XDG_CONFIG_HOME/hyde" "$XDG_STATE_HOME/hyde"
        marker="$XDG_CONFIG_HOME/hyde/.installed-from"
        failed=0
        regenerate=0

        # 1. Files. HyDE-owned files only when the pinned build changed.
        sync=""
        if [ "$(cat "$marker" 2>/dev/null)" != "${deployId}" ]; then
          sync="--sync"
          regenerate=1
        fi
        ${lib.getExe pkgs.python3} ${./hyde/deploy.py} --source ${hyde} $sync \
          ${lib.concatStringsSep " " (lib.mapAttrsToList (n: p: "--link ${n}=${p}") links)} \
          --archive wallbash-gtk=Source/arcs/Gtk_Wallbash.tar.gz \
          ${lib.concatStringsSep " " manifests} || failed=1

        # 2. Interpreters, where HyDE looks for its venv and luarocks tree.
        for pair in python_env=${hydePython} lua_env=${hydeLua}; do
          target="$XDG_STATE_HOME/hyde/''${pair%%=*}"
          if [ ! -e "$target" ] || [ -L "$target" ]; then
            ln -sfn "''${pair#*=}" "$target"
          fi
        done

        # 3. Let other modules add Hyprland settings in ~/.config/hypr/forge:
        #    HyDE loads the user's hyprland.lua last, which runs forge.lua.
        user_conf="$XDG_CONFIG_HOME/hypr/hyprland.lua"
        if [ -f "$user_conf" ] && ! grep -qF '/hypr/forge.lua")' "$user_conf"; then
          cat >> "$user_conf" <<'EOF'

    -- forge: settings from the NixOS configuration (~/.config/hypr/forge/).
    pcall(dofile, (os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")) .. "/hypr/forge.lua")
    EOF
        fi

        # 3b. Idle: dim, lock, display off, never suspend (the machine cannot
        #     sleep, see modules/core/desktop.nix). The dim step drives a
        #     laptop backlight, which a desktop monitor does not have.
        idle_conf="$XDG_CONFIG_HOME/hypr/hypridle.conf"
        if [ -f "$idle_conf" ] && [ ! -L "$idle_conf" ]; then
          sed -i -E \
            -e 's|^([[:space:]]*on-timeout[[:space:]]*=[[:space:]]*)systemctl suspend.*$|\1true # suspend is disabled on this machine|' \
            -e 's|^([[:space:]]*on-timeout[[:space:]]*=[[:space:]]*)brightnessctl -s && brightnessctl s 1%.*$|\1true # no backlight to dim|' \
            -e 's|^([[:space:]]*on-resume[[:space:]]*=[[:space:]]*)brightnessctl -r.*$|\1true|' \
            "$idle_conf"
          # lock after 10 minutes and switch the screen off after 15 (HyDE:
          # 2 and 5, which locked during a short pause at the desk)
          ${pkgs.perl}/bin/perl -0pi \
            -e 's/timeout = 120(\s*\n\s*on-timeout = loginctl lock-session)/timeout = 600$1/;' \
            -e 's/timeout = 300(\s*\n\s*on-timeout = hyprctl dispatch .*?dpms)/timeout = 900$1/;' \
            "$idle_conf"
        fi

        # 3c. HyDE's own settings file starts as an empty template. Fill it
        #     once with this machine's defaults; after that it is the user's.
        hyde_toml="$XDG_CONFIG_HOME/hyde/config.toml"
        if [ ! -s "$hyde_toml" ] || ! grep -qvE '^[[:space:]]*(#.*)?$|^"\$schema"' "$hyde_toml"; then
          install -m 644 ${hydeConfig} "$hyde_toml"
          "$HOME/.local/lib/hyde/config.lua" --no-daemon >>"$log_dir/config.log" 2>&1 || true
        fi

        # 3d. This machine's defaults, applied once per version of this list
        #     (bump defaults_version to apply a changed list again); anything
        #     the user picks afterwards in HyDE's menus is kept.
        defaults_version=1
        defaults_marker="$XDG_STATE_HOME/hyde/.forge-defaults"
        if [ "$(cat "$defaults_marker" 2>/dev/null)" != "$defaults_version" ]; then
          staterc="$HOME/.local/lib/hyde/staterc.sh"
          # Colours follow the wallpaper, always as a dark palette.
          "$staterc" set enableWallDcol 2
          # Animation preset (hyde/forge-motion.lua); the state file is
          # written in step 3e.
          write_anim_state=1
          "$staterc" set HYPR_ANIMATION forge-motion
          # Bar layout (hyde/waybar/forge.jsonc); applied by waybar.py below.
          "$staterc" set WAYBAR_LAYOUT_PATH "$XDG_CONFIG_HOME/waybar/layouts/forge.jsonc"
          "$staterc" set WAYBAR_LAYOUT_NAME forge
          "$staterc" set WAYBAR_STYLE_PATH "$XDG_CONFIG_HOME/waybar/styles/forge.css"
          install -m 644 "$XDG_CONFIG_HOME/waybar/layouts/forge.jsonc" "$XDG_CONFIG_HOME/waybar/config.jsonc"
          regenerate=1
          echo "$defaults_version" > "$defaults_marker"
        fi

        # 3e. The animation state runs forge-motion with dofile, not require:
        #     require caches the module, so a config reload would skip the
        #     hl.animation calls and fall back to Hyprland's defaults.
        anim_state="$XDG_STATE_HOME/hyde/lua_state/animations.lua"
        if [ "''${write_anim_state:-0}" = 1 ] || grep -q 'require, "forge-motion"' "$anim_state" 2>/dev/null; then
          mkdir -p "$(dirname "$anim_state")"
          cat > "$anim_state" <<EOF
    local _path = "$XDG_CONFIG_HOME/hypr/lua/animations/forge-motion.lua"
    local _ok, _t = pcall(dofile, _path)
    if not (_ok and type(_t) == "table") then _t = {} end
    _t.path = _path
    _t.key = "forge-motion"
    return _t
    EOF
        fi

        # 3g. Launcher style: older seeds pinned rofi.launch.style, which
        #     blocks HyDE's style picker. Drop that one key, and make
        #     forge-launchpad (the app grid; SUPER+Space is the search) the
        #     default once through staterc. SUPER+SHIFT+A still changes it.
        toml="$XDG_CONFIG_HOME/hyde/config.toml"
        if [ -f "$toml" ] && grep -qx 'style = "forge-launcher"' "$toml"; then
          sed -i '/^\[rofi\.launch\]/,/^\[/{/^style = "forge-launcher"$/d}' "$toml"
          "$HOME/.local/lib/hyde/config.lua" --no-daemon >>"$log_dir/config.log" 2>&1 || true
        fi
        # 3h. The screen moved from scale 1.25 to 1: bar and notification text
        #     seeded for 1.25 goes up a step, once (later edits are kept).
        scale_marker="$XDG_STATE_HOME/hyde/.forge-scale1"
        if [ -f "$toml" ] && [ ! -e "$scale_marker" ]; then
          sed -i -e '/^\[waybar\]/,/^\[/{s/^scale = 13$/scale = 14/;s/^icon_size = 16$/icon_size = 18/}' \
            -e '/^\[notification\]/,/^\[/{s/^font_size = 10$/font_size = 11/}' "$toml"
          "$HOME/.local/lib/hyde/config.lua" --no-daemon >>"$log_dir/config.log" 2>&1 || true
          touch "$scale_marker"
        fi
        # 3i. The same step for the menus (rofi), once.
        rofi_marker="$XDG_STATE_HOME/hyde/.forge-scale1-rofi"
        if [ -f "$toml" ] && [ ! -e "$rofi_marker" ]; then
          sed -i -e '/^\[rofi\]/,/^\[/{s/^scale = 11$/scale = 12/}' \
            -e '/^\[rofi\.launch\]/,/^\[/{s/^scale = 11$/scale = 12/}' "$toml"
          "$HOME/.local/lib/hyde/config.lua" --no-daemon >>"$log_dir/config.log" 2>&1 || true
          touch "$rofi_marker"
        fi
        launcher_marker="$XDG_STATE_HOME/hyde/.forge-launchpad-default"
        # forge-launcher is no longer a launcher style; move it to the grid
        if grep -qx 'rofiStyle="forge-launcher"' "$XDG_STATE_HOME/hyde/staterc" 2>/dev/null; then
          rm -f "$launcher_marker"
        fi
        if [ ! -e "$launcher_marker" ]; then
          "$HOME/.local/lib/hyde/staterc.sh" set rofiStyle forge-launchpad
          touch "$launcher_marker"
        fi

        # 3f. While the forge bar is the chosen one, keep its live copy current
        #     with the repo, and give the popovers a palette before the first
        #     colour change writes one.
        if grep -qx 'WAYBAR_LAYOUT_NAME="\?forge"\?' "$XDG_STATE_HOME/hyde/staterc" 2>/dev/null &&
          ! cmp -s "$XDG_CONFIG_HOME/waybar/layouts/forge.jsonc" "$XDG_CONFIG_HOME/waybar/config.jsonc"; then
          install -m 644 "$XDG_CONFIG_HOME/waybar/layouts/forge.jsonc" "$XDG_CONFIG_HOME/waybar/config.jsonc"
        fi
        if { [ ! -s "$XDG_CONFIG_HOME/eww/colors.scss" ] || [ ! -s "$XDG_CONFIG_HOME/swaync/forge-colors.css" ] || [ ! -s "$XDG_CACHE_HOME/hyde/wallbash/zen-theme.json" ] || ! grep -qs forge-contrast "$XDG_CACHE_HOME/hyde/wallbash/spotify-colors.css"; } && [ -f "$XDG_CONFIG_HOME/waybar/theme.css" ]; then
          ${forgeContrast}/bin/forge-contrast --eww "$XDG_CONFIG_HOME/eww/colors.scss" --gtk "$XDG_CONFIG_HOME/swaync/forge-colors.css" --zen "$XDG_CACHE_HOME/hyde/wallbash/zen-theme.json" --spotify "$XDG_CACHE_HOME/hyde/wallbash/spotify-colors.css" "$XDG_CONFIG_HOME/waybar/theme.css" || true
        fi

        # 4. Themes, then the colour state HyDE builds from the wallpaper.
        ${importThemes}
        if [ ! -s "$XDG_STATE_HOME/hyde/lua_state/hypr_theme.lua" ]; then
          regenerate=1
        fi
        if [ "$regenerate" = 1 ]; then
          echo "hyde: generating wallpaper cache and theme colours"
          # The theme step below sets the theme's own wallpaper and stops an
          # animated one: the wallpaper in use is noted here and put back after.
          prev_wall=$(readlink "$XDG_CACHE_HOME/hyde/wall.set" 2>/dev/null || true)
          prev_video=$(cat "$XDG_STATE_HOME/forge/wall-animated" 2>/dev/null || true)
          # XDG_SESSION_DESKTOP names waybar.py's unit: without it the bar is
          # started a second time as hyde-unknown-bar next to the session's.
          if ! timeout 240 bash -c '
            export XDG_SESSION_DESKTOP=Hyprland HYDE_SHELL_INIT=1 LIB_DIR="$HOME/.local/lib" SHARE_DIR="$XDG_DATA_HOME"
            source "$HOME/.local/lib/hyde/globalcontrol.sh" &&
              "$HOME/.local/lib/hyde/wallpaper/cache.sh" commence -t "" &&
              "$HOME/.local/lib/hyde/theme.switch.sh" -q &&
              "$HOME/.local/lib/hyde/waybar.py" --update
          ' >"$log_dir/bootstrap.log" 2>&1; then
            echo "hyde: theme generation failed, see $log_dir/bootstrap.log" >&2
            failed=1
          fi
          # back to the wallpaper in use, when a session is running to show it
          sig=$(ls -t "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -n1 || true)
          wallapply=/etc/profiles/per-user/$(id -un)/bin/forge-wallapply
          if [ -n "$sig" ] && [ -x "$wallapply" ]; then
            back=""
            if [ -n "$prev_video" ] && [ -f "$prev_video" ]; then
              back=$prev_video
            elif [ -n "$prev_wall" ] && [ -f "$prev_wall" ] &&
              [ "$(readlink "$XDG_CACHE_HOME/hyde/wall.set" 2>/dev/null)" != "$prev_wall" ]; then
              back=$prev_wall
            fi
            if [ -n "$prev_video" ] && [ "$back" = "$prev_video" ]; then
              # the video plays from its own unit, not from this activation
              systemctl --user restart forge-wallanim.service >/dev/null 2>&1 || true
            elif [ -n "$back" ]; then
              HYPRLAND_INSTANCE_SIGNATURE=$sig WAYLAND_DISPLAY=''${WAYLAND_DISPLAY:-wayland-1} \
                timeout 60 "$wallapply" "$back" >/dev/null 2>&1 || true
            fi
          fi
        fi

        # Record the revision only when everything worked, so a failed step
        # is retried on the next activation.
        if [ "$failed" = 0 ]; then
          echo "${deployId}" > "$marker"
        else
          echo "hyde: deployment incomplete; it will be retried on the next activation" >&2
        fi
      )
    fi
  '';
}
