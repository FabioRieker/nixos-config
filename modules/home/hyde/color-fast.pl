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
