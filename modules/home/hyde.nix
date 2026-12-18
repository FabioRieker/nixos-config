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

  # GObject typelibs for the scripts that use GLib/Gio, libnotify or
  # playerctl through introspection (Python gi and Lua lgi).
  typelibs = lib.makeSearchPath "lib/girepository-1.0" [
    pkgs.glib.out
    pkgs.gobject-introspection
    pkgs.libnotify
    pkgs.playerctl
  ];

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
        --prefix GI_TYPELIB_PATH : ${typelibs}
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
        --prefix GI_TYPELIB_PATH : ${typelibs}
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

  # HyDE only deploys starship.toml with the fish group; zsh uses it too.
  extraManifest = (pkgs.formats.toml { }).generate "forge-extra.toml" {
    starship.files = [
      {
        action = "preserve";
        source_root = "Configs/.config/starship";
        target_root = "\${XDG_CONFIG_HOME}/starship";
        paths = [ "starship.toml" ];
      }
    ];
  };

  manifests = map (d: "${hyde}/Scripts/dots/${d}.toml") dots ++ [ extraManifest ];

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
    dunst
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
    # HyDE's session setup refuses to start without luarocks on PATH; the Lua
    # modules themselves come from nix (hydeLua above).
    lua5_5.pkgs.luarocks
    # script dependencies
    bc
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
in
{
  home.packages = runtimePackages ++ [
    # Some scripts call `lua` directly and need these modules (lfs, dkjson...).
    (lib.hiPrio hydeLua)
    # hyde-shell is copied to ~/.local/bin; this makes it reachable from any
    # PATH (systemd units, non-login shells, scripts started by other tools).
    (pkgs.writeShellScriptBin "hyde-shell" ''
      exec "$HOME/.local/bin/hyde-shell" "$@"
    '')
  ];

  home.sessionPath = [ "$HOME/.local/bin" ];

  # Loader for ~/.config/hypr/forge/*.{lua,conf}; see hyde/forge-hook.lua.
  xdg.configFile."hypr/forge.lua".source = ./hyde/forge-hook.lua;

  # Hyprland settings owned by this module. Other modules add their own files
  # next to it.
  xdg.configFile."hypr/forge/desktop.lua".text = ''
    -- Spanish keyboard layout (managed by the NixOS configuration).
    hl.config({ input = { kb_layout = "es" } })
    -- Highest refresh rate: some monitors advertise a 50 Hz mode as preferred.
    hl.monitor({ output = "", mode = "highrr", position = "auto", scale = 1 })
  '';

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

        # 1. Files. HyDE-owned files only when the pinned revision changed.
        sync=""
        if [ "$(cat "$marker" 2>/dev/null)" != "${rev}" ]; then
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

        # 4. Themes, then the colour state HyDE builds from the wallpaper.
        ${importThemes}
        if [ ! -s "$XDG_STATE_HOME/hyde/lua_state/hypr_theme.lua" ]; then
          regenerate=1
        fi
        if [ "$regenerate" = 1 ]; then
          echo "hyde: generating wallpaper cache and theme colours"
          if ! timeout 240 bash -c '
            export HYDE_SHELL_INIT=1 LIB_DIR="$HOME/.local/lib" SHARE_DIR="$XDG_DATA_HOME"
            source "$HOME/.local/lib/hyde/globalcontrol.sh" &&
              "$HOME/.local/lib/hyde/wallpaper/cache.sh" commence -t "" &&
              "$HOME/.local/lib/hyde/theme.switch.sh" -q &&
              "$HOME/.local/lib/hyde/waybar.py" --update
          ' >"$log_dir/bootstrap.log" 2>&1; then
            echo "hyde: theme generation failed, see $log_dir/bootstrap.log" >&2
            failed=1
          fi
        fi

        # Record the revision only when everything worked, so a failed step
        # is retried on the next activation.
        if [ "$failed" = 0 ]; then
          echo "${rev}" > "$marker"
        else
          echo "hyde: deployment incomplete; it will be retried on the next activation" >&2
        fi
      )
    fi
  '';
}
