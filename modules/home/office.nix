# Office, notes and downloads.
#
# - LibreOffice (latest), Qt 6 build: it takes the desktop's palette and icons
#   from qt6ct like Dolphin. Menus in Spanish, spell check and hyphenation in
#   Spanish and English.
# - Obsidian for notes: Markdown files in ~/Notes, coloured from the
#   wallpaper through a CSS snippet wallbash rewrites on every change.
# - qBittorrent (Qt 6, same palette).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  vault = "${config.home.homeDirectory}/Notes";
  snippet = "forge-wallbash";
in
{
  home.packages = with pkgs; [
    libreoffice-qt6-fresh
    hunspellDicts.es_ES
    hunspellDicts.en_US
    hyphenDicts.es_ES
    hyphenDicts.en_US
    obsidian
    qbittorrent
  ];

  # --- LibreOffice: Spanish on first start ------------------------------------
  # Only seeds a profile that does not exist yet; later changes made in
  # Tools > Options stay.
  home.activation.libreofficeSpanish = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    reg="${config.xdg.configHome}/libreoffice/4/user/registrymodifications.xcu"
    if [ ! -e "$reg" ]; then
      run mkdir -p "$(dirname "$reg")"
      run cp --no-preserve=mode ${pkgs.writeText "registrymodifications.xcu" ''
        <?xml version="1.0" encoding="UTF-8"?>
        <oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
        <item oor:path="/org.openoffice.Setup/L10N"><prop oor:name="ooLocale" oor:op="fuse"><value>es-ES</value></prop></item>
        <item oor:path="/org.openoffice.Office.Linguistic/General"><prop oor:name="UILocale" oor:op="fuse"><value>es-ES</value></prop></item>
        <item oor:path="/org.openoffice.Office.Linguistic/General"><prop oor:name="DefaultLocale" oor:op="fuse"><value>es-ES</value></prop></item>
        </oor:items>
      ''} "$reg"
    fi
  '';

  # --- Obsidian ------------------------------------------------------------------
  # The palette as Obsidian's theme variables (dark base theme).
  xdg.dataFile."wallbash/always/forge-obsidian.dcol".text = ''
    ${vault}/.obsidian/snippets/${snippet}.css
    .theme-dark {
      --background-primary: #<wallbash_pry1>;
      --background-primary-alt: #<wallbash_pry2>;
      --background-secondary: #<wallbash_pry2>;
      --background-secondary-alt: #<wallbash_pry1>;
      --background-modifier-border: #<wallbash_1xa3>;
      --background-modifier-hover: #<wallbash_1xa2>;
      --text-normal: #<wallbash_txt1>;
      --text-muted: #<wallbash_1xa8>;
      --text-faint: #<wallbash_1xa6>;
      --text-accent: #<wallbash_1xa8>;
      --text-accent-hover: #<wallbash_1xa9>;
      --interactive-accent: #<wallbash_1xa6>;
      --interactive-accent-hover: #<wallbash_1xa7>;
      --text-on-accent: #<wallbash_pry1>;
      --text-selection: #<wallbash_1xa4>66;
      --color-accent: #<wallbash_1xa7>;
      --h1-color: #<wallbash_1xa9>;
      --h2-color: #<wallbash_1xa8>;
      --h3-color: #<wallbash_2xa8>;
      --link-color: #<wallbash_1xa8>;
      --link-external-color: #<wallbash_2xa8>;
      --titlebar-background: #<wallbash_pry1>;
      --titlebar-background-focused: #<wallbash_pry2>;
      --tab-container-background: #<wallbash_pry1>;
      --ribbon-background: #<wallbash_pry1>;
    }
  '';

  # A vault in ~/Notes, opened on first start, dark, with the snippet on.
  # Only written when missing: Obsidian owns these files afterwards.
  home.activation.obsidianVault = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "${vault}/.obsidian/snippets"
    app="${vault}/.obsidian/appearance.json"
    [ -e "$app" ] || run sh -c 'printf "%s\n" "$1" > "$2"' _ \
      '{"theme":"obsidian","enabledCssSnippets":["${snippet}"]}' "$app"
    # Until the next wallpaper change renders it, fill the snippet from the
    # current palette.
    css="${vault}/.obsidian/snippets/${snippet}.css"
    dcol="${config.xdg.cacheHome}/hyde/wall.dcol"
    tpl="${config.xdg.dataHome}/wallbash/always/forge-obsidian.dcol"
    if [ ! -s "$css" ] && [ -r "$dcol" ] && [ -r "$tpl" ]; then
      subst=$(${pkgs.gnused}/bin/sed -n 's/^dcol_\([a-z0-9_]*\)="\([0-9A-Fa-f]\{6\}\)"$/s|<wallbash_\1>|\2|g/p' "$dcol")
      run sh -c 'tail -n +2 "$1" | ${pkgs.gnused}/bin/sed "$2" > "$3"' _ "$tpl" "$subst" "$css"
    fi
    [ -n "$(ls -A "${vault}" | grep -v '^\.obsidian$')" ] || run sh -c 'printf "%s\n" "$1" > "$2"' _ \
      "# Notas" "${vault}/Inicio.md"
    reg="${config.xdg.configHome}/obsidian/obsidian.json"
    if [ ! -e "$reg" ]; then
      run mkdir -p "$(dirname "$reg")"
      run sh -c 'printf "%s\n" "$1" > "$2"' _ \
        '{"vaults":{"forgenotes0000001":{"path":"${vault}","ts":0,"open":true}},"updateDisabled":true}' "$reg"
    fi
  '';
}
