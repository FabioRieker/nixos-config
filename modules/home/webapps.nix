# Web apps that open in their own chromeless window (chromium --app), each
# with a separate profile so cookies and windows never mix with the browser.
#
# A URL may be fixed here or read at launch from a file under
# ~/.config/forge/, which keeps private addresses out of this repo. If the
# file is missing, the launcher sends a notification explaining what to do.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  urlDir = "${config.xdg.configHome}/forge";

  webApps = {
    server = {
      name = "Server";
      comment = "Dashboard of the home server";
      icon = "network-server";
      urlFile = "dashboard-url";
      key = "D";
    };
    assistant = {
      name = "Asistente";
      comment = "Assistant web app";
      icon = "system-help";
      urlFile = "assistant-url";
      key = "C";
    };
  };

  mkLauncher =
    id: app:
    pkgs.writeShellApplication {
      name = "forge-${id}";
      runtimeInputs = [
        pkgs.chromium
        pkgs.libnotify
        pkgs.coreutils
      ];
      text =
        (
          if app ? urlFile then
            ''
              file="${urlDir}/${app.urlFile}"
              url=$(head -n 1 "$file" 2>/dev/null | tr -d '[:space:]' || true)
              case "$url" in
                http://* | https://*) ;;
                *)
                  notify-send -a "${app.name}" -i "${app.icon}" "${app.name}: no address set" \
                    "Write the URL into ${urlDir}/${app.urlFile}, for example:
              mkdir -p ${urlDir} && echo https://dashboard.example > ${urlDir}/${app.urlFile}"
                  exit 1
                  ;;
              esac
            ''
          else
            ''
              url="${app.url}"
            ''
        )
        + ''
          exec chromium \
            --app="$url" \
            --user-data-dir="${config.xdg.dataHome}/forge-webapps/${id}" \
            --class="forge-${id}" \
            --ozone-platform-hint=auto \
            --no-first-run \
            --no-default-browser-check
        '';
    };

  launchers = lib.mapAttrs mkLauncher webApps;
in
{
  home.packages = [ pkgs.chromium ] ++ lib.attrValues launchers;

  # ~/.local/share/applications/<id>.desktop, picked up by rofi
  xdg.desktopEntries = lib.mapAttrs (id: app: {
    inherit (app) name comment icon;
    exec = lib.getExe launchers.${id};
    terminal = false;
    categories = [ "Network" ];
  }) webApps;

  # Each key is unbound first so ours is the only action on it
  # (HyDE uses SUPER+C for its text editor).
  xdg.configFile."hypr/forge/apps.conf".text = ''
    # Web app launchers, managed by home-manager (modules/home/webapps.nix)
  ''
  + lib.concatStrings (
    lib.mapAttrsToList (id: app: ''
      unbind = SUPER, ${app.key}
      bind = SUPER, ${app.key}, exec, ${lib.getExe launchers.${id}}
    '') webApps
  );
}
