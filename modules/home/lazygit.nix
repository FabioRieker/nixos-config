# lazygit with the wallpaper's colours. `lg` is a short alias, and a launcher
# entry opens it in kitty.
#
# lazygit merges every file listed in LG_CONFIG_FILE: the declarative config
# first, then the colours wallbash renders on each wallpaper change. The
# wrapper only sets a default, so tools that bring their own theme (LazyVim's
# lazygit integration) still win.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  theme = "${config.xdg.cacheHome}/hyde/wallbash/lazygit.yml";
  base = "${config.xdg.configHome}/lazygit/config.yml";

  lazygit = pkgs.symlinkJoin {
    name = "lazygit-wallbash";
    paths = [ pkgs.lazygit ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/lazygit --set-default LG_CONFIG_FILE "${base},${theme}"
      ln -s lazygit $out/bin/lg
    '';
  };
in
{
  home.packages = [ lazygit ];

  xdg.configFile."lazygit/config.yml".text = lib.generators.toYAML { } {
    gui = {
      nerdFontsVersion = "3";
      showIcons = true;
      border = "rounded";
      showRandomTip = false;
      showCommandLog = false;
    };
    disableStartupPopups = true;
    update.method = "never"; # updates come from nixpkgs
  };

  xdg.dataFile."wallbash/always/forge-lazygit.dcol".text = ''
    ${theme}
    gui:
      theme:
        activeBorderColor: ["#<wallbash_1xa7>", bold]
        inactiveBorderColor: ["#<wallbash_1xa3>"]
        searchingActiveBorderColor: ["#<wallbash_3xa7>", bold]
        optionsTextColor: ["#<wallbash_1xa8>"]
        selectedLineBgColor: ["#<wallbash_1xa2>"]
        inactiveViewSelectedLineBgColor: ["#<wallbash_pry2>"]
        cherryPickedCommitFgColor: ["#<wallbash_pry1>"]
        cherryPickedCommitBgColor: ["#<wallbash_2xa7>"]
        markedBaseCommitFgColor: ["#<wallbash_pry1>"]
        markedBaseCommitBgColor: ["#<wallbash_3xa7>"]
        unstagedChangesColor: ["#<wallbash_4xa7>"]
        defaultFgColor: ["#<wallbash_txt1>"]
  '';

  # lazygit refuses to start if a listed config file is missing: start with
  # an empty theme until the first wallpaper change renders the real one.
  home.activation.lazygitTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "${theme}" ]; then
      run mkdir -p "$(dirname "${theme}")"
      run sh -c 'echo "{}" > "$1"' _ "${theme}"
    fi
  '';

  xdg.desktopEntries.lazygit = {
    name = "Lazygit";
    genericName = "Git client";
    comment = "Terminal UI for git";
    exec = "kitty --class lazygit -e lazygit";
    icon = "git";
    terminal = false;
    categories = [
      "Development"
      "RevisionControl"
    ];
  };
}
