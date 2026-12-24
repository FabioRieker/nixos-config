# HyDE's default lock screen layout (hypr/hyprlock/HyDE.conf), made easier to
# read and quieter (perl -0pi, see package.nix). Every edit must match.
#  - no pointer drawn over the avatar and the password field
#  - the date and the splash line in the main text colour with a soft
#    shadow (the second text colour was dark grey on a dark picture), and the
#    splash line lifted off the bottom edge
#  - the media buttons ask playerctl quietly: with no player it wrote
#    "No players found" to the journal every second
my $n;
$n = s{(\n\s*disable_loading_bar = false\n)}{$1    hide_cursor = true\n};
die "hyprlock-layout: general block not found\n" unless $n == 1;
$n = s{color = \$wallbash_txt2_rgba(\n\s*font_size = 25\n)}{color = \$wallbash_txt1_rgba\n  shadow_passes = 2\n  shadow_size = 4$1};
die "hyprlock-layout: date label not found\n" unless $n == 1;
$n = s{(\$SPLASH_CMD[^\n]*\n\s*)color = \$wallbash_txt2_rgba(\n(?:[^\n]*\n){2}?\s*)position = 0, 0}{$1color = \$wallbash_txt1_rgba\n    shadow_passes = 2\n    shadow_size = 4$2position = 0, 3%};
die "hyprlock-layout: splash label not found\n" unless $n == 1;
$n = s{playerctl -l \| tail -n1}{playerctl -l 2>/dev/null | tail -n1};
die "hyprlock-layout: player lookup not found\n" unless $n == 1;
$n = s{playerctl status -p \$LAST_PLAYER \| grep}{playerctl status -p \$LAST_PLAYER 2>/dev/null | grep}g;
die "hyprlock-layout: expected two status calls, found $n\n" unless $n == 2;
$n = s{(onclick = playerctl -p \$LAST_PLAYER [a-z-]+)}{$1 2>/dev/null}g;
die "hyprlock-layout: expected three player buttons, found $n\n" unless $n == 3;
