# Games install to the games disk (/games), not the small system disk.
#
# Every launcher keeps its settings in mutable files that it rewrites, so the
# defaults are seeded only when the file does not exist yet; later changes
# made from the launchers' own settings are kept.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  games = "/games";
  steamRoot = "${config.xdg.dataHome}/Steam";
  steamLibrary = "${games}/SteamLibrary";

  # Steam's list of libraries. Steam adopts the second entry on its first
  # start because the folder already carries its own libraryfolder.vdf.
  steamFolders = pkgs.writeText "libraryfolders.vdf" ''
    "libraryfolders"
    {
    	"0"
    	{
    		"path"		"${steamRoot}"
    		"label"		""
    		"contentid"		"0"
    		"totalsize"		"0"
    		"apps"
    		{
    		}
    	}
    	"1"
    	{
    		"path"		"${steamLibrary}"
    		"label"		"Games disk"
    		"contentid"		"0"
    		"totalsize"		"0"
    		"apps"
    		{
    		}
    	}
    }
  '';

  steamLibraryMarker = pkgs.writeText "libraryfolder.vdf" ''
    "libraryfolder"
    {
    	"contentid"		"0"
    	"label"		"Games disk"
    }
  '';

  heroicConfig = pkgs.writeText "heroic-config.json" (
    builtins.toJSON {
      defaultSettings = {
        defaultInstallPath = "${games}/Heroic";
        defaultWinePrefix = "${games}/Heroic/Prefixes";
      };
      version = "v0";
    }
  );

  # Steam keeps the seeded library but picks the default install folder
  # itself on the first login; one reminder after that login.
  steamNote = pkgs.writeShellScript "forge-steam-library-note" ''
    marker="${config.xdg.stateHome}/forge/steam-library-note"
    [ -e "$marker" ] && exit 0
    [ -s "${steamRoot}/config/loginusers.vdf" ] || exit 0
    ${pkgs.libnotify}/bin/notify-send -a Steam -i steam "Games disk" \
      "To install games on /games by default: Steam > Settings > Storage, pick \"Games disk\", then ⋮ > Make default."
    mkdir -p "$(dirname "$marker")" && touch "$marker"
  '';

  lutrisSystem = pkgs.writeText "lutris-system.yml" ''
    system:
      game_path: ${games}/Lutris
  '';
in
{
  home.activation.gameLibraries = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    # Only when the games disk is mounted (it is owned by the user).
    if [ -w "${games}" ]; then
      run mkdir -p "${steamLibrary}/steamapps" "${games}/Heroic/Prefixes" "${games}/Lutris"
      if [ ! -e "${steamLibrary}/libraryfolder.vdf" ]; then
        run install -m644 ${steamLibraryMarker} "${steamLibrary}/libraryfolder.vdf"
      fi
      if [ ! -e "${steamRoot}/steamapps/libraryfolders.vdf" ]; then
        run mkdir -p "${steamRoot}/steamapps"
        run install -m644 ${steamFolders} "${steamRoot}/steamapps/libraryfolders.vdf"
      fi

      if [ ! -e "${config.xdg.configHome}/heroic/config.json" ]; then
        run install -Dm644 ${heroicConfig} "${config.xdg.configHome}/heroic/config.json"
      fi

      # Lutris reads ~/.config/lutris if it exists, ~/.local/share/lutris otherwise.
      lutris="${config.xdg.dataHome}/lutris"
      [ -d "${config.xdg.configHome}/lutris" ] && lutris="${config.xdg.configHome}/lutris"
      if [ ! -e "$lutris/system.yml" ]; then
        run install -Dm644 ${lutrisSystem} "$lutris/system.yml"
      fi
    fi
  '';

  xdg.configFile."hypr/forge/game-library.conf".text = ''
    exec-once = ${steamNote}
  '';
}
