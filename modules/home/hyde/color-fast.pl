# color.set.sh, made quicker for wallpaper changes (perl -0pi, see package.nix):
#  - the templates are rendered with xargs -P instead of GNU parallel, whose
#    Perl start-up cost three times per change;
#  - Hyprland gets the new colours in place (hypr/forge/recolor.lua) instead
#    of a full configuration reload when the script exits.
# Every edit must match, or the build stops.
my $n;
$n = s{    trap 'hyprctl -q reload' EXIT}{    trap 'hyprctl eval "dofile(\\"\$HOME/.config/hypr/forge/recolor.lua\\")" >/dev/null 2>&1 || hyprctl -q reload' EXIT};
die "color-fast: reload trap not found\n" unless $n == 1;
$n = s{(export -f fn_wallbash [^\n]*\n)}{$1forge_render() { xargs -d '\\n' -r -P "\$(nproc)" -I{} bash -c 'fn_wallbash "\$@"' _ {} "\${wallbashDirs[\@]}"; }\n};
die "color-fast: export line not found\n" unless $n == 1;
$n = s{parallel fn_wallbash \{\} "\$\{wallbashDirs\[\@\]\}" ::: "\$\{deployList\[\@\]\}"}{printf '%s\\n' "\${deployList[\@]}" | forge_render};
die "color-fast: deploy list render not found\n" unless $n == 1;
$n = s{\| parallel fn_wallbash \{\} "\$\{wallbashDirs\[\@\]\}"}{| forge_render}g;
die "color-fast: expected two piped renders, found $n\n" unless $n == 2;
# The substitution scripts (hundreds of sed rules) are rebuilt from the colour
# file on every change, which was most of the step's time. Keep them next to
# HyDE's per-wallpaper colour file, keyed by the colours actually used.
$n = s{\npreprocess_substitutions\n}{
forge_sub_key=\$(cat "\$dcol_file" \$( [ -f "\$HYDE_THEME_DIR/theme.dcol" ] && [ "\$enableWallDcol" -eq 0 ] && printf '%s' "\$HYDE_THEME_DIR/theme.dcol") 2>/dev/null | cksum | cut -d' ' -f1)
forge_sub_cache="\$dcolDir/forge-\$forge_sub_key.sub"
if [ -s "\$forge_sub_cache" ] && . "\$forge_sub_cache" && [ -n "\${NORMAL_SED_SCRIPT:-}" ]; then
    export NORMAL_SED_SCRIPT INVERTED_SED_SCRIPT
else
    preprocess_substitutions
    declare -p NORMAL_SED_SCRIPT INVERTED_SED_SCRIPT >"\$forge_sub_cache.\$\$" 2>/dev/null && mv -f "\$forge_sub_cache.\$\$" "\$forge_sub_cache"
fi
};
die "color-fast: preprocess call not found\n" unless $n == 1;
# KDE/dconf colours and the shader reload (~0.3 s) do not feed the templates:
# let them finish in the background.
$n = s{\nload_dconf_kdeglobals\n}{\nload_dconf_kdeglobals &\n};
die "color-fast: load_dconf_kdeglobals call not found\n" unless $n == 1;
# Hyprland's border colours used to change only when the script exited, a
# beat after the bar and the popovers. Render its colour file first and apply
# it at once (file watching stays off until the exit trap turns it back on).
$n = s{\nrender_failures=0\n}{
render_failures=0
forge_lua_tpl=\$(find -H "\${wallbashDirs[\@]}" -path "*/always/lua.dcol" 2>/dev/null | head -1)
if [ -n "\$forge_lua_tpl" ] && [ -n "\${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && fn_wallbash "\$forge_lua_tpl" "\${wallbashDirs[\@]}"; then
    hyprctl eval "forge_recolor_early = true; dofile(\\"\$HOME/.config/hypr/forge/recolor.lua\\")" >/dev/null 2>&1
fi
};
die "color-fast: render_failures init not found\n" unless $n == 1;
$n = s{(-path "\*/always\*" -name "\*\.dcol" 2>/dev/null \| awk '[^'\n]*') \| forge_render}{$1 | grep -v '/always/lua\\.dcol\$' | forge_render};
die "color-fast: always render not found\n" unless $n == 1;
