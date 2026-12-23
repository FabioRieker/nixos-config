# Dolphin: the file manager, set up to look tidy out of the box.
#
# Its config files stay mutable (HyDE ships dolphinrc and Dolphin rewrites
# them all the time), so the settings below are seeded once by activation and
# can be changed from Dolphin afterwards. Bumping `seedVersion` applies them
# again on the next switch.
#
# Look and colours come from Qt: Kvantum's wallbash theme plus the wallbash
# icon theme from icons.nix, both regenerated on every wallpaper change.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  seedVersion = "2";
  home = config.home.homeDirectory;
  kwrite = "${pkgs.kdePackages.kconfig}/bin/kwriteconfig6";

  # Same face and size as kitty, so the F4 terminal panel feels like the rest.
  monoFont = "CaskaydiaCove Nerd Font Mono,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1";

  # Thumbnailers from kio-extras, ffmpegthumbs and kdegraphics-thumbnailers.
  previewPlugins = lib.concatStringsSep "," [
    "imagethumbnail"
    "jpegthumbnail"
    "svgthumbnail"
    "exrthumbnail"
    "windowsimagethumbnail"
    "cursorthumbnail"
    "ffmpegthumbs"
    "audiothumbnail"
    "gsthumbnail" # PDF and PostScript
    "ebookthumbnail"
    "comicbookthumbnail"
    "djvuthumbnail"
    "opendocumentthumbnail"
    "kraorathumbnail"
    "rawthumbnail"
    "appimagethumbnail"
    "windowsexethumbnail"
  ];

  place = href: title: icon: ''
    <bookmark href="${href}">
     <title>${title}</title>
     <info>
      <metadata owner="http://freedesktop.org">
       <bookmark:icon name="${icon}"/>
      </metadata>
     </info>
    </bookmark>
  '';

  # The places panel, top to bottom. Devices and network shares are added by
  # Dolphin itself below these. kde_places_version stops it from re-adding its
  # own defaults (Music, Trash at the top...).
  places = pkgs.writeText "user-places.xbel" ''
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE xbel>
    <xbel xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks" xmlns:kdepriv="http://www.kde.org/kdepriv" xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">
     <info>
      <metadata owner="http://www.kde.org">
       <kde_places_version>4</kde_places_version>
       <GroupState-Places-IsHidden>false</GroupState-Places-IsHidden>
       <GroupState-Remote-IsHidden>false</GroupState-Remote-IsHidden>
       <GroupState-Devices-IsHidden>false</GroupState-Devices-IsHidden>
       <GroupState-RemovableDevices-IsHidden>false</GroupState-RemovableDevices-IsHidden>
       <GroupState-Tags-IsHidden>true</GroupState-Tags-IsHidden>
      </metadata>
     </info>
    ${place "file://${home}" "Home" "user-home"}
    ${place "file://${home}/Desktop" "Desktop" "user-desktop"}
    ${place "file://${home}/Documents" "Documents" "folder-documents"}
    ${place "file://${home}/Downloads" "Downloads" "folder-downloads"}
    ${place "file://${home}/Pictures" "Pictures" "folder-pictures"}
    ${place "file://${home}/Videos" "Videos" "folder-videos"}
    ${place "file://${home}/Projects" "Projects" "folder-development"}
    ${place "file:///games" "Games" "folder-games"}
    ${place "file:///mnt/movies" "Media" "folder-videos"}
    ${place "trash:/" "Trash" "user-trash"}
    </xbel>
  '';

  # Qt's saveState() blob, captured from Dolphin with that panel layout.
  panelLayout = "AAAA/wAAAAD9AAAAAwAAAAAAAACTAAAEEvwCAAAAAvsAAAAWAGYAbwBsAGQAZQByAHMARABvAGMAawgAAAAoAAABmgAAAAAA////+wAAABQAcABsAGEAYwBlAHMARABvAGMAawEAAAAoAAAEEgAAAEEA////AAAAAQAAALQAAANX/AIAAAAB+wAAABAAaQBuAGYAbwBEAG8AYwBrCAAAACgAAANXAAAAAAD///8AAAADAAAFSwAAALT8AQAAAAH7AAAAGAB0AGUAcgBtAGkAbgBhAGwARABvAGMAawgAAAAAAAAFSwAAAKkA////AAAEsQAABBIAAAAEAAAABAAAAAgAAAAI/AAAAAEAAAACAAAAAQAAABYAbQBhAGkAbgBUAG8AbwBsAEIAYQByAQAAAAD/////AAAAAAAAAAA=";

  # Default view for every folder (GlobalViewProps): details, folders first,
  # previews on.
  viewProps = pkgs.writeText "dolphin-global-view" ''
    [Dolphin]
    PreviewsShown=true
    SortFoldersFirst=true
    SortHiddenLast=true
    Version=4
    ViewMode=1
    VisibleRoles=Details_text,Details_size,Details_modificationtime,Details_type,CustomizedDetails

    [Settings]
    HiddenFilesShown=false
  '';
in
{
  home.packages = with pkgs.kdePackages; [
    kio-extras # image, SVG, office, AppImage... thumbnails; also sftp:/ smb:/
    kdegraphics-thumbnailers # PDF, RAW and Blender thumbnails
    konsole # only for the KPart behind Dolphin's terminal panel (F4)
  ];

  # kitty is the terminal: keep Konsole out of the launcher and menus.
  xdg.dataFile."applications/org.kde.konsole.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Konsole
    Exec=konsole
    Icon=utilities-terminal
    NoDisplay=true
  '';

  # Profile for the embedded terminal: wallbash colours and kitty's font.
  xdg.dataFile."konsole/Forge.profile".text = ''
    [Appearance]
    ColorScheme=Wallbash
    Font=${monoFont}

    [General]
    Name=Forge
    Parent=FALLBACK/
    TerminalMargin=6

    [Scrolling]
    ScrollBarPosition=2
  '';

  # Konsole colour scheme from the palette, with the same mapping as HyDE's
  # kitty template. Konsole reads it when a terminal (or the panel) opens.
  xdg.dataFile."wallbash/always/forge-konsole.dcol".text = ''
    ${config.xdg.dataHome}/konsole/Wallbash.colorscheme
    [General]
    Description=Wallbash
    Opacity=1

    [Background]
    Color=#<wallbash_pry1>
    [BackgroundIntense]
    Color=#<wallbash_pry2>
    [BackgroundFaint]
    Color=#<wallbash_pry1>
    [Foreground]
    Color=#<wallbash_txt1>
    [ForegroundIntense]
    Color=#<wallbash_txt1>
    [ForegroundFaint]
    Color=#<wallbash_1xa8>

    [Color0]
    Color=#<wallbash_ansi_black>
    [Color0Intense]
    Color=#<wallbash_ansi_black>
    [Color0Faint]
    Color=#<wallbash_ansi_black>
    [Color1]
    Color=#<wallbash_4xa9>
    [Color1Intense]
    Color=#<wallbash_4xa8>
    [Color1Faint]
    Color=#<wallbash_4xa7>
    [Color2]
    Color=#<wallbash_2xa9>
    [Color2Intense]
    Color=#<wallbash_2xa8>
    [Color2Faint]
    Color=#<wallbash_2xa7>
    [Color3]
    Color=#<wallbash_3xa9>
    [Color3Intense]
    Color=#<wallbash_3xa8>
    [Color3Faint]
    Color=#<wallbash_3xa7>
    [Color4]
    Color=#<wallbash_1xa7>
    [Color4Intense]
    Color=#<wallbash_1xa7>
    [Color4Faint]
    Color=#<wallbash_1xa6>
    [Color5]
    Color=#<wallbash_2xa7>
    [Color5Intense]
    Color=#<wallbash_2xa7>
    [Color5Faint]
    Color=#<wallbash_2xa6>
    [Color6]
    Color=#<wallbash_3xa7>
    [Color6Intense]
    Color=#<wallbash_3xa7>
    [Color6Faint]
    Color=#<wallbash_3xa6>
    [Color7]
    Color=#<wallbash_ansi_white>
    [Color7Intense]
    Color=#<wallbash_ansi_white>
    [Color7Faint]
    Color=#<wallbash_ansi_white>
  '';

  # After HyDE's own activation, which deploys its dolphinrc and view
  # settings over ours.
  home.activation.dolphinSeed = lib.hm.dag.entryAfter [ "writeBoundary" "hyde" ] ''
    marker="${config.xdg.stateHome}/forge/dolphin-seed"
    if [ "$(cat "$marker" 2>/dev/null)" != "${seedVersion}" ]; then
      rc="${config.xdg.configHome}/dolphinrc"
      w() { run ${kwrite} --file "$rc" "$@"; }

      w --group General --key GlobalViewProps true
      w --group General --key EditableUrl false # breadcrumbs
      w --group General --key ShowFullPath false
      w --group General --key ShowStatusBar FullWidth
      w --group General --key ShowZoomSlider false
      w --group General --key RememberOpenedTabs false
      w --group General --key BrowseThroughArchives true
      w --group General --key ShowSelectionToggle false
      w --group General --key UseTabForSwitchingSplitView true
      w --group MainWindow --key MenuBar Disabled # hamburger menu instead
      w --group "MainWindow" --group "Toolbar mainToolBar" --key IconSize 22
      w --group "MainWindow" --group "Toolbar mainToolBar" --key ToolButtonStyle IconOnly
      w --group PlacesPanel --key IconSize 22
      w --group DetailsMode --key PreviewSize 32
      w --group DetailsMode --key ExpandableFolders true
      w --group DetailsMode --key SidePadding 12
      w --group CompactMode --key PreviewSize 32
      w --group IconsMode --key PreviewSize 80
      w --group IconsMode --key MaximumTextLines 2
      w --group PreviewSettings --key Plugins "${previewPlugins}"
      w --group PreviewSettings --key MaximumRemoteSize 0
      w --group InformationPanel --key previewsAutoPlay false

      # Dolphin's embedded terminal uses Konsole's default profile.
      run ${kwrite} --file "${config.xdg.configHome}/konsolerc" \
        --group "Desktop Entry" --key DefaultProfile Forge.profile

      # Double click to open, everywhere Qt asks the platform theme.
      for qt in qt5ct qt6ct; do
        f="${config.xdg.configHome}/$qt/$qt.conf"
        [ -f "$f" ] && run ${pkgs.gnused}/bin/sed -i \
          's/^activate_item_on_single_click=.*/activate_item_on_single_click=0/' "$f"
      done
      run ${kwrite} --file "${config.xdg.configHome}/kdeglobals" --group KDE --key SingleClick false

      # Window layout: places panel on the left; folders, information and
      # terminal panels closed (F7, F11, F4 open them). Replaces HyDE's saved
      # layout, which had the information panel open on the right.
      run ${kwrite} --file "${config.xdg.stateHome}/dolphinstaterc" --group State --key State "${panelLayout}"

      run install -Dm644 ${viewProps} \
        "${config.xdg.dataHome}/dolphin/view_properties/global/.directory"
      run install -Dm644 ${places} "${config.xdg.dataHome}/user-places.xbel"

      run mkdir -p "$(dirname "$marker")"
      run sh -c 'echo "$1" > "$2"' _ "${seedVersion}" "$marker"
    fi
  '';
}
