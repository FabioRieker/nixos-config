# The rofi menus' shared look and the launcher's app entries.
#
# hyde/forge-menu.rasi is imported by every forge menu (launchpad, launcher,
# keybinds, clipboard, games) and appended to HyDE's own launcher styles
# (hyde/package.nix): one selection colour, the desktop's icon theme, one
# scrollbar.
#
# A few app entries are renamed or re-iconed so the launchpad's grid reads
# cleanly: short names that fit under the icon, round icons like the rest.
#
# kitty runs as one process for every window (`kitty -1`): each extra
# window cost a whole new kitty (~80 MB) plus its two helper processes.
# SUPER+T, the dock and the launcher all start it through this entry.
{ pkgs, ... }:

let
  # An entry that stays installed but is not listed in the launcher.
  hide = name: {
    text = ''
      [Desktop Entry]
      Type=Application
      Name=${name}
      NoDisplay=true
    '';
  };
in
{
  # Helpers, not apps: rofi's own launcher and theme selector (the desktop
  # has its menus), uwsm's unit helper, Blueman's adapter dialog (the
  # Bluetooth manager opens it).
  xdg.dataFile."applications/rofi.desktop" = hide "Rofi";
  xdg.dataFile."applications/rofi-theme-selector.desktop" = hide "Rofi Theme Selector";
  xdg.dataFile."applications/uuctl.desktop" = hide "uuctl";
  xdg.dataFile."applications/blueman-adapters.desktop" = hide "Bluetooth Adapters";

  xdg.configFile."rofi/themes/forge-menu.rasi".source = ./hyde/forge-menu.rasi;
  xdg.configFile."rofi/themes/forge-keybinds.rasi".source = ./hyde/forge-keybinds.rasi;
  xdg.configFile."rofi/themes/forge-list.rasi".source = ./hyde/forge-list.rasi;

  # Names that fit under a launchpad icon.
  xdg.dataFile."applications/kitty.desktop".text = ''
    [Desktop Entry]
    Version=1.0
    Type=Application
    Name=kitty
    GenericName=Terminal emulator
    Comment=Fast, feature-rich, GPU based terminal
    TryExec=kitty
    StartupNotify=true
    Exec=kitty -1
    Icon=kitty
    Categories=System;TerminalEmulator;
    X-TerminalArgExec=--
    X-TerminalArgTitle=--title
    X-TerminalArgAppId=--class
    X-TerminalArgDir=--working-directory
    X-TerminalArgHold=--hold
  '';

  xdg.dataFile."applications/org.neovim.nvim.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Neovim
    GenericName=Text Editor
    Comment=Edit text files
    TryExec=nvim
    Exec=nvim %F
    Terminal=true
    Icon=nvim
    Keywords=Text;editor;
    Categories=Utility;TextEditor;Development;ConsoleOnly;
    StartupNotify=false
    MimeType=text/english;text/plain;text/x-makefile;text/x-c++hdr;text/x-c++src;text/x-chdr;text/x-csrc;text/x-java;text/x-moc;text/x-pascal;text/x-tcl;text/x-tex;application/x-shellscript;text/x-c;text/x-c++;
  '';
  xdg.dataFile."applications/nm-connection-editor.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Network Connections
    Comment=Manage and change your network connection settings
    Icon=preferences-system-network
    Exec=nm-connection-editor
    Terminal=false
    StartupNotify=true
    Categories=GTK;Settings;X-GNOME-NetworkSettings;
  '';
}
