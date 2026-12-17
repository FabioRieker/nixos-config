{ pkgs, ... }:
let
  # Paints every OpenRGB device with HyDE's current accent colour.
  #
  # The colour comes from a wallbash template (see modules/home/extra-apps.nix)
  # that HyDE renders on every theme or wallpaper change; when that file does not
  # exist yet we fall back to the dominant colour of the current wallpaper.
  forge-rgb-sync = pkgs.writeShellApplication {
    name = "forge-rgb-sync";
    runtimeInputs = [
      pkgs.openrgb
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      cache="''${XDG_CACHE_HOME:-$HOME/.cache}/hyde"
      color="''${1:-}"

      if [ -z "$color" ] && [ -s "$cache/wallbash/forge-rgb" ]; then
        color=$(head -n1 "$cache/wallbash/forge-rgb")
      fi
      if [ -z "$color" ] && [ -e "$cache/wall.dcol" ]; then
        color=$(grep -m1 '^dcol_1xa6=' "$cache/wall.dcol" | cut -d'"' -f2)
      fi

      color=''${color#\#}
      color=''${color:0:6}
      if ! [[ $color =~ ^[0-9A-Fa-f]{6}$ ]]; then
        echo "forge-rgb-sync: no HyDE colour found (pass one as RRGGBB)" >&2
        exit 1
      fi

      # Talk to the system OpenRGB server (no local detection, no root needed).
      # Prefer the hardware "Static" mode so the colour survives without a
      # running client; fall back to direct per-LED colour for devices without it.
      client=(--client 127.0.0.1:6742 --nodetect --noautoconnect)
      if ! openrgb "''${client[@]}" --mode static --color "$color" >/dev/null 2>&1; then
        openrgb "''${client[@]}" --color "$color" >/dev/null
      fi
      echo "forge-rgb-sync: #$color"
    '';
  };
in
{
  # OpenRGB SDK server on localhost. Both controllers (the board's RGB controller and the
  # fan hub) are USB devices passed through to the guest, so only the udev
  # rules shipped with OpenRGB are needed; there is no motherboard SMBus to probe
  # inside a virtual machine.
  services.hardware.openrgb = {
    enable = true;
    motherboard = null;
  };

  environment.systemPackages = [ forge-rgb-sync ];
}
