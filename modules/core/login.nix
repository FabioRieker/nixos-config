# Login screen: SDDM (Wayland greeter) with our own lock-screen style theme
# (modules/core/login/). It shows the wallpaper of the last desktop session,
# blurred once the user starts typing, with the accent colour of that session.
#
# The greeter runs as the `sddm` user and cannot read the home directory, so
# the desktop pushes what it needs into /var/lib/forge/login, a directory the
# desktop user owns and everyone can read:
#   wallpaper.jpg, wallpaper-blur.jpg  copies of HyDE's current wallpaper
#   theme.conf.user                    colours from the wallbash palette
# Both are refreshed by a wallbash template on every wallpaper or theme change,
# and once at login in case the template has never run. Nothing personal is in
# the repo: the image only ever lives on the machine.
{
  lib,
  pkgs,
  user,
  ...
}:

let
  stateDir = "/var/lib/forge/login";

  # A theme's config file may have a `.user` sibling with overrides; SDDM reads
  # both. Pointing that sibling out of the store lets the palette change
  # without rebuilding the theme.
  theme = pkgs.runCommand "sddm-theme-forge" { } ''
    dir=$out/share/sddm/themes/forge
    mkdir -p $dir
    cp ${./login/Main.qml} $dir/Main.qml
    cp ${./login/metadata.desktop} $dir/metadata.desktop
    cp ${./login/theme.conf} $dir/theme.conf
    ln -s ${stateDir}/theme.conf.user $dir/theme.conf.user
  '';

  # Copies the current wallpaper and a heavily blurred version for the greeter.
  # Blurring a downscaled copy is fast and gives a smooth, frosted result.
  # Skips the work when the wallpaper has not changed since the last run.
  sync = pkgs.writeShellApplication {
    name = "forge-login-sync";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.imagemagick
    ];
    text = ''
      dst=${stateDir}
      [ -w "$dst" ] || exit 0
      src=$(readlink -f "''${XDG_CACHE_HOME:-$HOME/.cache}/hyde/wall.set") || exit 0
      [ -f "$src" ] || exit 0

      stamp="$src $(stat -c %Y "$src")"
      if [ "$(cat "$dst/.source" 2>/dev/null)" = "$stamp" ] && [ -s "$dst/wallpaper-blur.jpg" ]; then
        exit 0
      fi

      # [0]: first frame of animated wallpapers.
      magick "''${src}[0]" -auto-orient -resize '3440x1440^' -strip -quality 90 "$dst/.wallpaper.jpg"
      magick "$dst/.wallpaper.jpg" -resize 8% -blur 0x5 -resize '3440x1440^' \
        -modulate 96,112 -quality 88 "$dst/.wallpaper-blur.jpg"
      chmod 0644 "$dst/.wallpaper.jpg" "$dst/.wallpaper-blur.jpg"
      mv -f "$dst/.wallpaper.jpg" "$dst/wallpaper.jpg"
      mv -f "$dst/.wallpaper-blur.jpg" "$dst/wallpaper-blur.jpg"
      echo "$stamp" > "$dst/.source"
    '';
  };
in
{
  services.displayManager.sddm = {
    theme = "forge";
    # QtQuick.Effects (blur, shadows, masks) ships with qtdeclarative.
    extraPackages = [ pkgs.kdePackages.qtdeclarative ];
  };

  environment.systemPackages = [
    theme
    sync
  ];

  # The theme's typeface; the icons come from the Nerd Fonts symbols font.
  fonts.packages = [ pkgs.inter ];

  systemd.tmpfiles.rules = [
    "d /var/lib/forge 0755 root root -"
    "d ${stateDir} 0755 ${user} users -"
  ];

  home-manager.users.${user} = {
    # Rendered by wallbash on every wallpaper/theme change; the command after
    # the `|` runs once the file is written.
    xdg.dataFile."wallbash/always/forge-login.dcol".text = ''
      ${stateDir}/theme.conf.user|${pkgs.coreutils}/bin/nice -n 19 ${lib.getExe sync}
      [General]
      Accent="#<wallbash_1xa7>"
      Surface="#<wallbash_pry1>"
      Text="#<wallbash_txt1>"
    '';

    systemd.user.services.forge-login-sync = {
      Unit.Description = "Copy the current wallpaper for the login screen";
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe sync;
        Nice = 19;
        IOSchedulingClass = "idle";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
