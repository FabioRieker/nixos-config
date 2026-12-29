# HyDE's dotfiles, scripts and deployment manifests, patched for NixOS.
#
# Nothing here is linked into $HOME: the activation script in ../hyde.nix
# copies these files as ordinary writable files, the way HyDE's own installer
# does, because wallbash rewrites many of them on every theme change.
{
  lib,
  stdenvNoCC,
  autoPatchelfHook,
  perl,
  imagemagick,
  src,
  python,
  lua,
  wlogout,
  nerd-fonts,
  hyprpolkitagent,
  wrappedPrograms,
}:

let
  # nixpkgs wraps some programs, so their process is called `.name-wrapped`
  # and `pgrep -x name` / `killall name` never match. Rewrite the lookups,
  # but only for programs that really are wrapped in this nixpkgs.
  renameWrapped = lib.concatMapStringsSep "\n" (
    { name, package }:
    ''
      if [ -e ${package}/bin/.${name}-wrapped ]; then
        grep -rlZE '(pgrep|pkill|killall)[^|;&]*\b${name}\b|"-x", "${name}"' Configs \
          | xargs -0r sed -i -E \
              -e 's/((pgrep|pkill)( -[A-Za-z0-9+]+)* -x )"?${name}"?\b/\1.${name}-wrapped/g' \
              -e 's/(killall( -[A-Za-z0-9]+)* )${name}\b/\1.${name}-wrapped/g' \
              -e 's/"-x", "${name}"/"-x", ".${name}-wrapped"/g'
      fi
    ''
  ) wrappedPrograms;
in
stdenvNoCC.mkDerivation {
  pname = "hyde";
  version = src.shortRev or "unknown";
  inherit src;

  nativeBuildInputs = [
    autoPatchelfHook
    perl
    imagemagick
  ];

  dontConfigure = true;
  dontBuild = true;

  postPatch = ''
        # Interpreters: HyDE expects a uv-managed venv and a luarocks tree; both
        # are provided by nix instead (see ../hyde.nix).
        grep -rlZE '^#! ?/usr/bin/(env )?python3?$' Configs \
          | xargs -0r sed -i -E '1s|^#! ?/usr/bin/(env )?python3?$|#!${python}/bin/python|'
        grep -rlZ '^#!/usr/bin/env lua$' Configs \
          | xargs -0r sed -i '1s|^#!/usr/bin/env lua$|#!${lua}/bin/lua|'
        substituteInPlace Configs/.local/bin/hyde-shell \
          --replace-fail 'exec lua "' 'exec ${lua}/bin/lua "' \
          --replace-fail 'elif command -v lua &>/dev/null' 'elif true' \
          --replace-fail '< <(lua -e' '< <(${lua}/bin/lua -e'
        # Shells activate HyDE's Lua mode only if readelf finds Lua linked into
        # Hyprland, but on NixOS that path is a wrapper; look at the program it
        # wraps. Otherwise every new shell printed "Hyprland lacks Lua support".
        substituteInPlace Configs/.local/lib/hyde/shell/activate \
          --replace-fail '_hyprbin=$(find_hyprland_bin) || return 1' \
                         '_hyprbin=$(find_hyprland_bin) || return 1
        _hyprbin=$(readlink -f "$_hyprbin")
        [ -e "''${_hyprbin%/*}/.''${_hyprbin##*/}-wrapped" ] && _hyprbin="''${_hyprbin%/*}/.''${_hyprbin##*/}-wrapped"'

        ${renameWrapped}

        # Hard-coded FHS paths.
        sed -i 's|/usr/bin/xdg-open|xdg-open|g; s|/usr/bin/rofi|rofi|g' \
          Configs/.config/dunst/dunstrc Configs/.config/dunst/dunst.conf Configs/.local/share/hyde/dunst.conf
        sed -i 's|/usr/share/wlogout|${wlogout}/share/wlogout|g' Configs/.config/wlogout/*.css
        substituteInPlace Configs/.local/lib/hyde/polkitkdeauth.sh \
          --replace-fail '"/usr/libexec/hyprpolkitagent"' '"${hyprpolkitagent}/libexec/hyprpolkitagent"'
        substituteInPlace Configs/.config/uwsm/env.d/01-gpu.sh \
          --replace-fail '"/usr/lib/dri/nvidia_drv_video.so"' '"/run/opengl-driver/lib/dri/nvidia_drv_video.so"'

        # The wallpaper cache treats a colour file as stale unless it has exactly
        # 89 lines, but wallbash now writes 91 (two ANSI colours were added). Every
        # theme or wallpaper change re-ran the colour extraction (~2 s) because of
        # it. Only a truncated file is stale.
        substituteInPlace Configs/.local/lib/hyde/wallpaper/cache.sh \
          --replace-fail '"$dcolDir/$x_hash.dcol")" -ne 89 ]' '"$dcolDir/$x_hash.dcol")" -lt 89 ]'

        # Start the new wallpaper's transition first, then build its colours
        # during it at low priority. The colour step no longer restarts the bar
        # or reloads the compositor (color-fast.pl), so it is light enough to
        # share the CPU with the transition. (The backend is waited for through
        # a status file, so wallpaper.sh can still read its result later
        # without waiting on the process twice.)
        substituteInPlace Configs/.local/lib/hyde/wallpaper/core.sh \
          --replace-fail '        local cache_output' \
                         '        local cache_output
            # the picture starts its transition at once, before the cache
            # check (which takes ~0.2 s even when everything is cached)
            # a still picture set any other way than as a video poster
            # (next/previous keys, slideshow) ends an animated wallpaper
            if [ -z "''${FORGE_WALL_POSTER:-}" ]; then
                forge-wallapply --stop 2>/dev/null
            fi
            if [ -n "$wallpaper_backend" ] && [ -x "$LIB_DIR/hyde/wallpaper.$wallpaper_backend.sh" ]; then
                early_backend_status="$(mktemp)"
                { "$LIB_DIR/hyde/wallpaper.$wallpaper_backend.sh" "''${wallList[setIndex]}"; echo $? >"$early_backend_status"; } &
                early_backend_pid=$!
                wenv="''${XDG_CONFIG_HOME:-$HOME/.config}/forge/wallpaper.env"
                [ -f "$wenv" ] && . "$wenv"
            fi' \
          --replace-fail '        if ! cache_output=$("$LIB_DIR/hyde/wallpaper/cache.sh" commence' \
                         '        # the cache check runs alongside the picture upload (it used to
            # wait for it, which put ~0.3 s between picture and colours)
            if ! cache_output=$(nice -n 10 "$LIB_DIR/hyde/wallpaper/cache.sh" commence' \
          --replace-fail '        if ! "$LIB_DIR/hyde/color.set.sh" "''${wallList[setIndex]}"; then' \
                         '        # the colours are rendered while the picture fades in, at low
            # priority so the transition keeps its frames, and every surface
            # reloads its style in place: picture and colours land together
            if ! nice -n 10 "$LIB_DIR/hyde/color.set.sh" "''${wallList[setIndex]}"; then'
        substituteInPlace Configs/.local/lib/hyde/wallpaper.sh \
          --replace-fail '        "$LIB_DIR/hyde/wallpaper.$wallpaper_backend.sh" "$wallSet" || backend_status=$?' \
                         '        if [ -n "''${early_backend_pid:-}" ]; then
                wait "$early_backend_pid" 2>/dev/null
                backend_status="$(cat "$early_backend_status" 2>/dev/null || echo 0)"
                rm -f "$early_backend_status"
            else
                "$LIB_DIR/hyde/wallpaper.$wallpaper_backend.sh" "$wallSet" || backend_status=$?
            fi'

        # Session menu (CTRL+ALT+DEL, the bar's power button): a centred row of
        # four cards over the blurred wallpaper. Suspend and hibernate are gone:
        # this machine never sleeps. The card size follows the logical monitor.
        cp ${./wlogout/layout} Configs/.config/wlogout/layout_1
        # one icon set for the four cards: the bar's Material glyphs, white
        symbols=$(find ${nerd-fonts.symbols-only}/share/fonts -name 'SymbolsNerdFontMono-Regular.ttf' | head -1)
        for pair in lock:󰌾 logout:󰍃 reboot:󰜉 shutdown:󰐥; do
          magick -background none -fill white -font "$symbols" -pointsize 190 label:"''${pair#*:}" \
            -gravity center -extent 256x256 "Configs/.config/wlogout/icons/''${pair%%:*}_white.png"
        done
        cp ${./wlogout/style.css} Configs/.config/wlogout/style_1.css
        substituteInPlace Configs/.local/lib/hyde/logoutlaunch.sh \
          --replace-fail 'wlColms=6' 'wlColms=4
            lw=$((x_mon * 100 / hypr_scale)) lh=$((y_mon * 100 / hypr_scale))
            export card=$((lh / 4)) && export gap=$((card / 12))
            side=$(((lw - 4 * card - 8 * gap) / 2)) top=$(((lh - card * 6 / 5) / 2))
            wlMargins="-L $side -R $side -T $top -B $top"' \
          --replace-fail 'export fntSize=$((y_mon * 2 / 100))' 'export fntSize=$((y_mon * 100 / hypr_scale / 64))' \
          --replace-fail '-c 0 -r 0 -m 0 --layout' '-c 0 -r 0 -m 0 ''${wlMargins:-} --layout'

        # Kitty and rofi at the sizes this desktop is designed for: a readable
        # terminal on the 110 PPI screen at scale 1, and launcher corners that match the
        # window rounding instead of tripling it. kitty's background is
        # see-through (the blurred wallpaper behind) while its text stays solid.
        substituteInPlace Configs/.config/kitty/hyde.conf \
          --replace-fail 'font_size 9.0' 'font_size 12.0' \
          --replace-fail 'window_padding_width 25' 'window_padding_width 18' \
          --replace-fail '#background_opacity 0.60' "$(printf 'background_opacity 0.72\ndynamic_background_opacity yes')"
        substituteInPlace Configs/.local/lib/hyde/rofilaunch.sh \
          --replace-fail 'wind_border=$((hypr_border * 3))' 'wind_border=$((hypr_border * 3 / 2))' \
          --replace-fail 'elem_border=$((hypr_border * 2))' 'elem_border=$((hypr_border * 5 / 6))'

        # Readable bar and menus on any wallpaper: after wallbash writes the
        # waybar and rofi palettes, forge-contrast clamps the panel lightness and
        # lifts the text to WCAG contrast (modules/home/desktop/forge-contrast.py).
        # Upstream then restarted the whole bar; the bar reloads its style by
        # itself when theme.css changes, so it now stays on screen. The palette
        # is rendered to a staging file and theme.css written once, already
        # corrected and in one rename (never truncated): the bar used to change
        # colour twice, ~0.4 s apart.
        substituteInPlace Configs/.local/share/wallbash/theme/waybar.dcol \
          --replace-fail '$HOME/.config/waybar/theme.css|' '$HOME/.cache/hyde/wallbash/waybar-theme.css|forge-contrast --eww "$HOME/.config/eww/colors.scss" --gtk "$HOME/.config/swaync/forge-colors.css" --zen "$HOME/.cache/hyde/wallbash/zen-theme.json" --spotify "$HOME/.cache/hyde/wallbash/spotify-colors.css" --install "$HOME/.config/waybar/theme.css" "$HOME/.cache/hyde/wallbash/waybar-theme.css"; eww ping >/dev/null 2>&1 && eww reload >/dev/null 2>&1; swaync-client --reload-css >/dev/null 2>&1; forge-dock reload >/dev/null 2>&1; forge-osd reload >/dev/null 2>&1; ' \
          --replace-fail 'pgrep -x .waybar-wrapped > /dev/null 2>&1 && hyde-shell waybar --update' ':'
        substituteInPlace Configs/.local/share/wallbash/theme/rofi.dcol \
          --replace-fail '$HOME/.config/rofi/theme.rasi' '$HOME/.config/rofi/theme.rasi|forge-contrast "$HOME/.config/rofi/theme.rasi"'

        # Terminal: wallbash's sixteen colours were all near the same light tint
        # of the wallpaper (red, green and blue alike), and color8 the same
        # near-black as the background. The template is rendered to a staging
        # file with the wallpaper's four main colours as comments, and
        # forge-contrast writes kitty's theme.conf from it in one rename: red,
        # green and yellow keep their meaning, blue, magenta and cyan take the
        # wallpaper's accents, everything readable on the background. kitty.sh
        # then reloads every kitty window in place (SIGUSR1).
        substituteInPlace Configs/.local/share/wallbash/theme/kitty.dcol \
          --replace-fail "\''${confDir}/kitty/theme.conf|\''${WALLBASH_SCRIPTS}/kitty.sh" \
                         '$HOME/.cache/hyde/wallbash/kitty-theme.conf|forge-contrast --kitty "$HOME/.config/kitty/theme.conf" "$HOME/.cache/hyde/wallbash/kitty-theme.conf" || install -m 644 "$HOME/.cache/hyde/wallbash/kitty-theme.conf" "$HOME/.config/kitty/theme.conf"; ''${WALLBASH_SCRIPTS}/kitty.sh' \
          --replace-fail 'cursor_text_color       #<wallbash_txt4>' 'cursor_text_color       #<wallbash_txt4>

    # forge-wall pry1 #<wallbash_pry1>
    # forge-wall pry2 #<wallbash_pry2>
    # forge-wall pry3 #<wallbash_pry3>
    # forge-wall pry4 #<wallbash_pry4>'

        # Notifications: swaync instead of dunst, drawn like the bar's popovers
        # (forge-desktop.lua starts it; the files are ../desktop/swaync).
        cp ${../desktop/swaync/config.json} Configs/.config/swaync/config.json
        cp ${../desktop/swaync/user-style.css} Configs/.config/swaync/user-style.css

        # Wallpaper transitions (a fixed choice and the length can be set in the
        # wallpaper settings, ~/.config/forge/wallpaper.env): the picker uses the
        # default (grows from the pointer, where the click was; forge-desktop.lua),
        # next/previous (SUPER+ALT+Right/Left) wipe in from that side. Upstream
        # overwrote the next/previous choice with the default; the curve is a
        # soft ease instead of an overshoot. awww gets a copy already cut to the screen size
        # (forge-wallscale), so it does not resize a 4K-8K picture every time.
        # forge-walltrans runs it, for the optional ASCII transition.
        substituteInPlace Configs/.local/lib/hyde/wallpaper.awww.sh \
          --replace-fail 'xtrans=$WALLPAPER_AWWW_TRANSITION_DEFAULT
    [ -z "$xtrans" ] && xtrans="grow"' 'wenv="''${XDG_CONFIG_HOME:-$HOME/.config}/forge/wallpaper.env"
    [ -f "$wenv" ] && . "$wenv"
    case "$WALLPAPER_SET_FLAG" in
        n) xtrans=wipe xangle=0 ;;
        p) xtrans=wipe xangle=180 ;;
        *) xtrans="''${WALLPAPER_AWWW_TRANSITION_DEFAULT:-grow}" xangle=0 ;;
    esac
    [ -n "$FORGE_WALL_TRANSITION" ] && xtrans="$FORGE_WALL_TRANSITION"' \
          --replace-fail '--transition-bezier .43,1.19,1,.4' '--transition-bezier .25,.1,.25,1 --transition-angle "''${xangle:-0}"' \
          --replace-fail 'awww img "$(readlink -f "$selected_wall")"' 'forge-walltrans awww img "$(forge-wallscale get "$(readlink -f "$selected_wall")")"' \
          --replace-fail '--transition-pos "$(hyprctl cursorpos | grep -E '"'"'^[0-9]'"'"' || echo "0,0")"' '--transition-pos "''${xpos:-$(hyprctl cursorpos | grep -E '"'"'^[0-9]'"'"' || echo "0,0")}"'

        # Lock screen: fades in and out, the password field animates.
        cat >>Configs/.local/share/hypr/hyprlock.conf <<'HYPRLOCK'

    animations {
        enabled = true
        bezier = forgeOut, 0.22, 1, 0.36, 1
        animation = fadeIn, 1, 4, forgeOut
        animation = fadeOut, 1, 3, forgeOut
        animation = inputFieldDots, 1, 2, forgeOut
        animation = inputFieldFade, 1, 3, forgeOut
        animation = inputFieldWidth, 1, 3, forgeOut
        animation = inputFieldColors, 1, 3, forgeOut
    }
    HYPRLOCK

        # The lock screen's layout (the default one HyDE's theme points at):
        # big clock and date, a glass media card while something plays
        # (forge-lockmedia), a glass password field, no pointer.
        cp ${./hyprlock-forge.conf} Configs/.config/hypr/hyprlock/HyDE.conf

        # udiskie still mounts drives and notifies, but draws no coloured tray icon.
        substituteInPlace Configs/.local/share/hypr/lua/variables.lua \
          --replace-fail 'udiskie --no-automount --smart-tray' 'udiskie --no-automount --no-tray'

        # Launcher styles (SUPER+SHIFT+A): every style shows the text being typed,
        # and forge-launcher is one of the choices, with a drawn preview.
        for f in Configs/.local/share/hyde/rofi/themes/style_*.rasi; do
      # the desktop's icon theme and the selection every menu shares
      sed -i 's/icon-theme:\( *\)"Tela-circle-dracula"/icon-theme:\1"Tela-circle-wallbash"/' "$f"
      printf '\n@import "~/.config/rofi/themes/forge-menu.rasi"\n' >>"$f"
          perl -0pi -e 's/(\n(?:entry|inputbar)\s*\{[^}]*?enabled:\s*)false/$1true/g' "$f"
          # ...and an inputbar with no fill of its own would be drawn white
          perl -0pi -e 's/(\ninputbar\s*\{)((?:(?!background-color)[^}])*\})/$1\n    background-color:            transparent;$2/' "$f"
          # an entry these styles used to hide has no look of its own (white box)
          cat >>"$f" <<'RASI'

    entry {
        background-color:            transparent;
        text-color:                  @main-fg;
        cursor-color:                @main-fg;
        vertical-align:              0.0;
        padding:                     1em;
        placeholder:                 "Search";
        placeholder-color:           @main-fg;
        cursor:                      text;
    }
    RASI
        done
        # forge-launcher (the list) is not offered as a launcher style: SUPER+Space
        # already is that search. Clipboard and wallpaper settings use it from
        # ~/.config/rofi/themes.
        cp ${./forge-launchpad.rasi} Configs/.local/share/hyde/rofi/themes/forge-launchpad.rasi
        magick -size 600x400 xc:'#1e1e2e' -fill '#181825' -stroke '#585b70' \
          -draw 'roundrectangle 200,30 400,64 10,10' -stroke none -fill '#45475a' \
          -draw 'roundrectangle 60,96 150,186 18,18' -draw 'roundrectangle 190,96 280,186 18,18' \
          -draw 'roundrectangle 320,96 410,186 18,18' -draw 'roundrectangle 450,96 540,186 18,18' \
          -draw 'roundrectangle 60,226 150,316 18,18' -draw 'roundrectangle 190,226 280,316 18,18' \
          -draw 'roundrectangle 320,226 410,316 18,18' -draw 'roundrectangle 450,226 540,316 18,18' \
          Configs/.local/share/hyde/rofi/assets/forge-launchpad.png

        # The menus ask gsettings for the icon theme, which fails without the
        # GNOME schemas installed; rofi then fell back to another icon set than
        # the rest of the desktop. Read the same key from dconf directly.
        grep -rl "gsettings get org.gnome.desktop.interface icon-theme" Configs | while read -r f; do
          sed -i "s|gsettings get org.gnome.desktop.interface icon-theme|dconf read /org/gnome/desktop/interface/icon-theme|g" "$f"
        done
        substituteInPlace Configs/.local/lib/hyde/rofilaunch.sh \
          --replace-fail 'i_override="$(get_hyprConf "ICON_THEME")"' 'i_override="$(dconf read /org/gnome/desktop/interface/icon-theme 2>/dev/null | tr -d "\047")"
    [ -n "$i_override" ] || i_override="$(get_hyprConf "ICON_THEME")"'

        # Faster colour step on wallpaper changes: see color-fast.pl.
        perl -0pi ${./color-fast.pl} Configs/.local/lib/hyde/color.set.sh

        # Colour emoji in menus, prompts and notifications -> Nerd Font glyphs.
        perl ${./no-emoji.pl} Configs

    # Keybind hint: see keybinds-hint.pl.
    perl -0pi ${./keybinds-hint.pl} Configs/.local/lib/hyde/keybinds_hint.sh
    substituteInPlace Configs/.local/lib/hyde/keybinds_hint.sh \
      --replace-fail '@forgeFormat@' '${./keybinds-format.awk}'

    # The forge launcher styles keep their own corners (forge-menu.rasi); HyDE's
    # styles are drawn for 1080p, so their text is scaled up a third here.
    substituteInPlace Configs/.local/lib/hyde/rofilaunch.sh \
      --replace-fail 'r_override="window {border: ''${hypr_width}px; border-radius: ''${wind_border}px;} element {border-radius: ''${elem_border}px;}"' \
                     'r_override="window {border: ''${hypr_width}px; border-radius: ''${wind_border}px;} element {border-radius: ''${elem_border}px;}"
    [[ $rofi_config == forge-* ]] && r_override=""
    [[ $rofi_config == style_* ]] && font_scale=$((font_scale * 4 / 3))'

        # GTK themes are extracted into ~/.local/share/themes, not into the
        # read-only system profile, so keep themesDir pointing at the former.
        substituteInPlace Configs/.local/lib/hyde/theme.switch.sh \
          --replace-fail 'if [ -d /run/current-system/sw/share/themes ]; then' 'if false; then' \
          --replace-fail 'GTK_THEME=''${__GTK_THEME:-$GTK_THEME}' 'GTK_THEME=''${__GTK_THEME:-$GTK_THEME}
        # forge: while colours follow the wallpaper, GTK apps follow them too
        # (the theme files name a fixed GTK theme), in dark mode.
        [ "$(sed -n "s/^enableWallDcol=\"\{0,1\}\([0-9]\).*/\1/p" "''${XDG_STATE_HOME:-$HOME/.local/state}/hyde/staterc" 2>/dev/null)" != 0 ] && GTK_THEME=Wallbash-Gtk' \
          --replace-fail 'toml_write "$confDir/gtk-3.0/settings.ini" "Settings" "gtk-theme-name" "$GTK_THEME"' 'toml_write "$confDir/gtk-3.0/settings.ini" "Settings" "gtk-theme-name" "$GTK_THEME"
    toml_write "$confDir/gtk-3.0/settings.ini" "Settings" "gtk-application-prefer-dark-theme" "1"
    dconf write /org/gnome/desktop/interface/gtk-theme "'"'"'$GTK_THEME'"'"'" 2>/dev/null
    dconf write /org/gnome/desktop/interface/color-scheme "'"'"'prefer-dark'"'"'" 2>/dev/null'
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/Scripts $out/Source
    cp -r Configs $out/Configs
    cp -r Scripts/dots Scripts/dots-groups Scripts/themepatcher.lst $out/Scripts/
    cp -r Source/arcs $out/Source/arcs
    # Prebuilt helper that HyDE ships; it is not deployed and not needed.
    rm -f $out/Configs/.local/bin/hyde-ipc
    runHook postInstall
  '';

  meta = {
    description = "HyDE dotfiles patched for NixOS";
    homepage = "https://github.com/HyDE-Project/HyDE";
    license = lib.licenses.gpl3Only;
    platforms = lib.platforms.linux;
  };
}
