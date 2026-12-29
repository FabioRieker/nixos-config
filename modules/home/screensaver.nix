# Screensaver and lock screen: after five idle minutes the session locks
# and the lock screen is the screensaver (the logo and the time taking
# turns in animated text-mode scenes); any key or mouse movement brings up
# the password prompt. See pkgs/forge-screensaver, desktop/forge-lock.sh
# and desktop/forge-screensaver.sh (the same scenes in a window, by hand).
# The scenes also play on the desktop (forge-layer-run): a short intro as
# the session starts, ASCII wallpapers in the wallpaper picker, and an
# optional ASCII wallpaper change (desktop/forge-walltrans.sh).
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
          imagemagick
        ]
      )
    }:$PATH"
    ${builtins.readFile ./desktop/forge-screensaver.sh}
  '';
  walltrans = pkgs.writeShellScriptBin "forge-walltrans" ''
    PATH="${
      lib.makeBinPath (
        with pkgs;
        [
          runner
          imagemagick
          coreutils
          util-linux
          gnused
        ]
      )
    }:$PATH"
    ${builtins.readFile ./desktop/forge-walltrans.sh}
  '';
  lock = pkgs.writeShellScriptBin "forge-lock" ''
    PATH="${
      lib.makeBinPath (
        with pkgs;
        [
          runner
          wrapper
          hyprlock
          procps
          coreutils
          util-linux
          gnused
        ]
      )
    }:$PATH"
    ${builtins.readFile ./desktop/forge-lock.sh}
  '';
in
{
  home.packages = [
    runner
    wrapper
    lock
    walltrans
  ];

  # The screensaver window drawn as it is, and a failed lock screen
  # replaceable by hyprlock.
  xdg.configFile."hypr/forge/screensaver.lua".source = ./hyde/forge-screensaver.lua;

  # hypridle: lock at 5 minutes idle with the lock screen (the screen goes
  # off at 15; see hyde.nix); the lock key and sleep lock the same way.
  # The file is HyDE's own, so it is edited in place: the lock command, an
  # older screensaver-window listener taken out, the 5-minute lock added.
  home.activation.forgeScreensaver = lib.hm.dag.entryAfter [ "hyde" ] ''
    idle_conf="''${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hypridle.conf"
    if [ -f "$idle_conf" ] && [ ! -L "$idle_conf" ]; then
      ${pkgs.perl}/bin/perl -0pi -e '
        s{^\$LOCK_CMD = (?!forge-lock ).*$}{\$LOCK_CMD = forge-lock # the screensaver lock screen, hyprlock if it fails}m;
        s{# // --- Listener: screensaver after 300s idle ---\nlistener \{\n    timeout = 300\n    on-timeout = forge-screensaver\n    on-resume = forge-screensaver stop\n\}\n\n}{};
        s{(# // --- Listener: Lock)}{# // --- Listener: lock screen (the screensaver) after 300s idle ---\nlistener {\n    timeout = 300\n    on-timeout = loginctl lock-session\n}\n\n$1} unless /Listener: lock screen \(the screensaver\)/;
      ' "$idle_conf"
    fi
  '';
}
