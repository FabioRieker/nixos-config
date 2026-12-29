# shellcheck shell=bash
# --- the rebuild view (forge-rebuild) and the day's first greeting (forge-buenosdias) ---
gr_dir=$(mktemp -d)
chmod 777 "$gr_dir"
check "rebuild-bin" asuser sh -c 'command -v forge-rebuild && command -v nh'
check "rebuild-shell-functions" grep -q 'rebuild() { forge-rebuild switch' "/home/$U/.config/zsh/.zshrc"
# without a terminal it is plain nh: a dry build prints nh's own lines only
gr_plain() { ! asuser env NH_OS_FLAKE="path:/home/$U/nixos-config" forge-rebuild build --dry </dev/null 2>&1 | grep -q '█▀▀'; }
check "rebuild-plain-without-terminal" gr_plain
check "greeting-bin" asuser sh -c 'command -v forge-buenosdias'
check "greeting-window-rule" grep -q 'forge-buenosdias' "/home/$U/.config/hypr/forge/buenosdias.lua"
check "greeting-with-session" grep -q 'forge-buenosdias start' "/home/$U/.config/hypr/forge/desktop.lua"
# on/off and once a day, in a state folder of its own (no window: off first)
gr_toggle() {
  local st="XDG_STATE_HOME=$gr_dir"
  asuser env "$st" forge-buenosdias off >/dev/null && [ "$(asuser env "$st" forge-buenosdias status)" = off ] &&
    asuser env "$st" forge-buenosdias start && [ "$(sed -n 2p "$gr_dir/forge/buenosdias")" = "" ] &&
    asuser env "$st" forge-buenosdias on >/dev/null && [ "$(asuser env "$st" forge-buenosdias status)" = on ]
}
check "greeting-toggle" gr_toggle
# the card drawn without a window, in Spanish, never with the machine's name
gr_preview() {
  asuser env XDG_STATE_HOME="$gr_dir" forge-buenosdias preview "$gr_dir/card.png" && [ -s "$gr_dir/card.png" ] &&
    grep -Eq 'Buen(os días|as tardes|as noches)' "/home/$U/.cache/forge/buenosdias.pango" &&
    ! grep -qi forge "/home/$U/.cache/forge/buenosdias.pango"
}
check "greeting-preview" gr_preview
rm -rf "$gr_dir"
