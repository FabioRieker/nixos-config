# Icons in the wallpaper's colour.
#
# Tela-circle draws every folder, place and many app icons with one accent
# colour. At build time the icons that use it are copied out of the theme
# (about 800 SVGs per mode); on every wallpaper or theme change a wallbash
# hook swaps that colour for the palette's accent and writes the result to
# ~/.local/share/icons/Tela-circle-wallbash, which inherits the rest of the
# untouched theme. One cp and one sed over a few hundred small files: well
# under a second.
#
# No icon-theme.cache is written for the generated theme, so toolkits never
# read a stale cache; they scan its few directories instead.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  themeName = "Tela-circle-wallbash";

  # Any variant works as a template; purple is the one whose colour we replace.
  variant = "purple";
  placeholder = "7e57c2";

  tela = pkgs.tela-circle-icon-theme.override { colorVariants = [ variant ]; };

  # dark/ and light/ hold only the icons that carry the accent, resolved out
  # of the theme's symlinks, plus an index.theme that falls back to the stock
  # theme of the same mode for everything else.
  template = pkgs.runCommand "tela-circle-wallbash-template" { } ''
    for mode in dark light; do
      src=${tela}/share/icons/Tela-circle-${variant}-$mode
      dst=$out/$mode
      mkdir -p "$dst"
      (
        cd "$src"
        # grep exits 1 for batches without a match; that is expected.
        find -L 16 22 24 32 scalable symbolic -name '*.svg' -print0 \
          | { xargs -0 grep -lisZ '#${placeholder}' || true; } \
          | xargs -0 cp -L --parents --no-preserve=mode -t "$dst"
      )
      # HiDPI directories are aliases of the normal ones, as in Tela itself.
      for d in 16 22 24 32 scalable; do
        [ -d "$dst/$d" ] && ln -s "$d" "$dst/$d@2x"
      done
      sed -e 's/^Name=.*/Name=Tela circle wallbash/' \
          -e "s/^Inherits=.*/Inherits=Tela-circle-${variant}-$mode,hicolor,Adwaita,breeze/" \
          "$src/index.theme" > "$dst/index.theme"
    done
  '';

  apply = pkgs.writeShellApplication {
    name = "forge-icons";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gnused
      util-linux # flock
      dconf
      dbus
    ];
    text = ''
      conf="${config.xdg.cacheHome}/hyde/wallbash/forge-icons.conf"
      icons="${config.xdg.dataHome}/icons"
      dst="$icons/${themeName}"

      accent=$(sed -n 's/^accent=//p' "$conf")
      mode=$(sed -n 's/^mode=//p' "$conf")
      [[ $accent =~ ^[0-9A-Fa-f]{6}$ ]] || { echo "forge-icons: bad accent '$accent'" >&2; exit 1; }
      [ "$mode" = light ] || mode=dark

      # Wallbash may fire twice in a row (theme switch + wallpaper).
      exec 9>"''${XDG_RUNTIME_DIR:-/tmp}/forge-icons.lock"
      flock 9

      stamp="${template} $mode $accent"
      if [ "$(cat "$dst/.stamp" 2>/dev/null)" != "$stamp" ]; then
        mkdir -p "$icons"
        tmp=$(mktemp -d "$icons/.${themeName}.XXXXXX")
        cp -r --no-preserve=mode,ownership "${template}/$mode/." "$tmp/"
        find "$tmp" -type f -name '*.svg' -exec sed -i "s/#${placeholder}/#$accent/gI" {} +
        printf '%s\n' "$stamp" > "$tmp/.stamp"
        chmod 755 "$tmp"
        # Swap in one step so no app ever sees a half-written theme.
        if [ -d "$dst" ]; then
          mv --exchange -T "$tmp" "$dst"
          rm -rf "$tmp"
        else
          mv -T "$tmp" "$dst"
        fi
      fi

      # HyDE's theme switch sets the theme's own icon set first; point every
      # toolkit back at the generated one.
      key=/org/gnome/desktop/interface/icon-theme
      if [ "$(dconf read "$key")" != "'${themeName}'" ]; then
        dconf write "$key" "'${themeName}'"
      fi
      setkey() { # file key value
        [ -f "$1" ] || return 0
        grep -q "^$2=$3\$" "$1" || sed -i "s|^$2=.*|$2=$3|" "$1"
      }
      cfg="${config.xdg.configHome}"
      setkey "$cfg/qt5ct/qt5ct.conf" icon_theme "${themeName}"
      setkey "$cfg/qt6ct/qt6ct.conf" icon_theme "${themeName}"
      setkey "$cfg/gtk-3.0/settings.ini" gtk-icon-theme-name "${themeName}"
      setkey "$cfg/gtk-4.0/settings.ini" gtk-icon-theme-name "${themeName}"
      setkey "$HOME/.gtkrc-2.0" gtk-icon-theme-name "\"${themeName}\""
      if [ -f "$cfg/kdeglobals" ]; then
        if grep -q '^\[Icons\]' "$cfg/kdeglobals"; then
          sed -i '/^\[Icons\]/,/^\[/ s|^Theme=.*|Theme=${themeName}|' "$cfg/kdeglobals"
        else
          printf '\n[Icons]\nTheme=${themeName}\n' >> "$cfg/kdeglobals"
        fi
      fi

      # Running KDE apps (Dolphin, Ark, Konsole...) reload their icons on this
      # signal; GTK notices the new directory on its next lookup.
      dbus-send --session --type=signal /KIconLoader org.kde.KIconLoader.iconChanged int32:0 || true
    '';
  };
in
{
  home.packages = [ tela ];

  # Rendered by HyDE on every wallpaper/theme change, then runs the hook.
  xdg.dataFile."wallbash/always/forge-icons.dcol".text = ''
    ${config.xdg.cacheHome}/hyde/wallbash/forge-icons.conf|${lib.getExe apply}
    accent=<wallbash_1xa5>
    mode=<wallbash_mode>
  '';
}
