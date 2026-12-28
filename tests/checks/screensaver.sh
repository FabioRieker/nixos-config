# shellcheck shell=bash
# --- the screensaver (forge-screensaver): every scene drawn without a window ---
ss_dir=$(mktemp -d)
chmod 777 "$ss_dir"
check "screensaver-bins" asuser sh -c 'command -v forge-screensaver && command -v forge-screensaver-run'
check "screensaver-thirteen-effects" test "$(asuser forge-screensaver-run list | wc -l)" -eq 13
# A whole scene of every effect at 5 frames a second on a small grid: it
# runs to the end, draws something, and never shows the machine's name.
ss_scene() { # EFFECT [ARGS...]
  local e=$1 out
  shift
  out=$(asuser forge-screensaver-run frames --effect "$e" --cols 120 --rows 40 --fps 5 --seconds 34 --seed 1 --no-palette "$@" 2>/dev/null) || return 1
  [ "${#out}" -gt 2000 ] && ! grep -qi forge <<<"$out"
}
ss_all() {
  local e
  for e in $(asuser forge-screensaver-run list | awk '{ print $1 }'); do
    ss_scene "$e" --logo-only "$@" || return 1
  done
}
check "screensaver-every-effect" ss_all
# the angular logos in every effect, taking turns
check "screensaver-every-effect-every-logo" ss_all --logo aleatorio
# the eleven drawn logos (the default) in every effect, on a full screen
ss_big() {
  local e
  for e in $(asuser forge-screensaver-run list | awk '{ print $1 }'); do
    asuser forge-screensaver-run frames --effect "$e" --logo-only --cols 344 --rows 68 --fps 2 --seconds 120 --seed 3 --no-palette >/dev/null 2>&1 || return 1
  done
}
check "screensaver-drawn-logos-full-screen" ss_big
# the clock across midnight: digits and the date re-form in the hold
check "screensaver-clock-midnight" ss_scene disolver --clock --clock-start 23:59:52
ss_styles() {
  local s
  for s in $(asuser forge-screensaver-run logos | awk '{ print $1 }') aleatorio elegidos; do
    asuser forge-screensaver-run frames --logo "$s" --cols 90 --rows 30 --seconds 3 --no-palette >/dev/null 2>&1 || return 1
  done
}
check "screensaver-styles" ss_styles
check "screensaver-eighteen-logos" test "$(asuser forge-screensaver-run logos | wc -l)" -eq 18
# the logo choice, in a state folder of its own
ss_logo() {
  local st="XDG_STATE_HOME=$ss_dir"
  [ "$(asuser env "$st" XDG_CONFIG_HOME="$ss_dir/none" forge-screensaver logo)" = elegidos ] &&
    asuser env "$st" forge-screensaver logo filo,sello &&
    [ "$(asuser env "$st" forge-screensaver logo)" = filo,sello ] &&
    ! asuser env "$st" forge-screensaver logo nada 2>/dev/null &&
    asuser env "$st" forge-screensaver logo aleatorio &&
    [ "$(asuser env "$st" forge-screensaver logo)" = aleatorio ]
}
check "screensaver-logo-choice" ss_logo
# the idle switch, in a state folder of its own
ss_toggle() {
  local st="XDG_STATE_HOME=$ss_dir"
  asuser env "$st" forge-screensaver off &&
    [ "$(asuser env "$st" forge-screensaver status)" = off ] &&
    asuser env "$st" forge-screensaver why | grep -qx off &&
    asuser env "$st" forge-screensaver on &&
    [ "$(asuser env "$st" forge-screensaver status)" = on ]
}
check "screensaver-toggle" ss_toggle
check "screensaver-idle-listener" grep -q 'on-timeout = forge-screensaver$' "/home/$U/.config/hypr/hypridle.conf"
check "screensaver-before-lock" awk '/on-timeout = forge-screensaver$/ { s = prev } /on-timeout = loginctl lock-session/ { l = prev } { if ($1 == "timeout") prev = $3 } END { exit !(s > 0 && s < l) }' "/home/$U/.config/hypr/hypridle.conf"
check "screensaver-window-rule" grep -qF 'forge\\.screensaver' "/home/$U/.config/hypr/forge/screensaver.lua"
# the animated wallpaper rests while it shows (forge-wallpause)
mkdir -p "$ss_dir/wp"
printf '[{"name":"DP-1","x":0,"y":0,"width":3440,"height":1440,"scale":1,"dpmsStatus":true,"activeWorkspace":{"id":1},"specialWorkspace":{"id":0}}]\n' >"$ss_dir/wp/monitors.json"
echo '[]' >"$ss_dir/wp/clients.json"
touch "$ss_dir/wp/screensaver"
chmod -R a+rwX "$ss_dir"
ss_wallpause() { [ "$(asuser env FORGE_WALLPAUSE_STATE="$ss_dir/wp" XDG_CONFIG_HOME="$ss_dir/none" forge-wallpause why)" = screensaver ]; }
check "screensaver-pauses-wallpaper" ss_wallpause
rm -rf "$ss_dir"
