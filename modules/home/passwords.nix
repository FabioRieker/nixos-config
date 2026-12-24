# Password search for a Bitwarden-compatible server: rbw (a CLI client that
# keeps the vault unlocked in a small daemon) behind a rofi picker.
#
# SUPER + SHIFT + B opens it (HyDE uses SUPER + P for screenshots). Enter
# copies the password; the menu's own shortcuts copy the user name or the
# TOTP code. The clipboard is cleared after 30 seconds.
#
# The server address and the account are set locally, never here:
#   rbw config set base_url https://<server>
#   rbw config set email <address>
#   rbw login
{
  config,
  lib,
  pkgs,
  ...
}:

let
  rbw = lib.getExe pkgs.rbw;

  picker = pkgs.writeShellApplication {
    name = "forge-passwords";
    runtimeInputs = with pkgs; [
      rbw
      rofi-rbw-wayland
      jq
    ];
    text = ''
      email=$(rbw config show 2>/dev/null | jq -r '.email // empty')
      if [ -z "$email" ]; then
        rofi -theme "''${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes/forge-list.rasi" -markup -e \
          "<b>Passwords are not set up yet</b>
      Connect a Bitwarden or Vaultwarden account once, in a terminal:

      <tt>rbw config set base_url SERVER_URL
      rbw config set email ACCOUNT_EMAIL
      rbw login</tt>"
        exit 0
      fi
      exec rofi-rbw
    '';
  };
in
{
  home.packages = [
    pkgs.rbw
    picker
  ];

  xdg.configFile."rofi-rbw.rc".text = ''
    action = copy
    clear-after = 30
    selector = rofi
    selector-args = -theme forge-list -p Passwords
    clipboarder = wl-copy
    typer = wtype
    prompt = Passwords
  '';

  # rbw asks for the master password through pinentry; the Qt one follows the
  # Kvantum theme. Set once in rbw's own (mutable) config.
  home.activation.rbwPinentry = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -e "${config.xdg.configHome}/rbw/config.json" ]; then
      run ${rbw} config set pinentry ${lib.getExe pkgs.pinentry-qt}
    fi
  '';

  xdg.configFile."hypr/forge/passwords.conf".text = ''
    bindd = SUPER SHIFT, B, [Utilities] passwords, exec, ${lib.getExe picker}
  '';
}
