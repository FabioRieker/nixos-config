# Screensaver: after five idle minutes an animated text-mode scene fills
# every screen (the logo and the time taking turns), well before the lock
# at ten. Any key or mouse movement ends it. See pkgs/forge-screensaver and
# desktop/forge-screensaver.sh.
{ pkgs, lib, ... }:

let
  runner = pkgs.callPackage ../../pkgs/forge-screensaver { };
  wrapper = pkgs.writeShellScriptBin "forge-screensaver" ''
    PATH="${
      lib.makeBinPath (
        with pkgs;
        [
          runner
          kitty
          jq
          procps
          coreutils
          util-linux
          gnused
          gnugrep
        ]
      )
    }:$PATH"
    ${builtins.readFile ./desktop/forge-screensaver.sh}
  '';
in
{
  home.packages = [
    runner
    wrapper
  ];

  # One fullscreen window per screen, drawn as it is.
  xdg.configFile."hypr/forge/screensaver.lua".source = ./hyde/forge-screensaver.lua;

  # hypridle: start it at 5 minutes idle (the lock is at 10, the screen goes
  # off at 15; see hyde.nix). The file is HyDE's own, so the listener is
  # added in place, once, before the lock listener.
  home.activation.forgeScreensaver = lib.hm.dag.entryAfter [ "hyde" ] ''
    idle_conf="''${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hypridle.conf"
    if [ -f "$idle_conf" ] && [ ! -L "$idle_conf" ] && ! grep -q 'forge-screensaver' "$idle_conf"; then
      ${pkgs.perl}/bin/perl -0pi -e 's{(# // --- Listener: Lock)}{# // --- Listener: screensaver after 300s idle ---\nlistener {\n    timeout = 300\n    on-timeout = forge-screensaver\n    on-resume = forge-screensaver stop\n}\n\n$1}' "$idle_conf"
    fi
  '';
}
