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
# hypridle: the lock screen locks, at 5 minutes, before the screen goes off
check "lock-cmd" grep -q '^\$LOCK_CMD = forge-lock ' "/home/$U/.config/hypr/hypridle.conf"
check "lock-at-five-minutes" awk '/^listener/ { t = 0 } $1 == "timeout" { t = $3 } /on-timeout = loginctl lock-session/ && !l { l = t } END { exit !(l == 300) }' "/home/$U/.config/hypr/hypridle.conf"
check "lock-no-window-listener" sh -c "! grep -q 'on-timeout = forge-screensaver' /home/$U/.config/hypr/hypridle.conf"
check "lock-bins" asuser sh -c 'command -v forge-lock && command -v forge-lock-run'
check "lock-pam-service" test -f /etc/pam.d/forge-lock
check "lock-restore-allowed" grep -q 'allow_session_lock_restore = true' "/home/$U/.config/hypr/forge/screensaver.lua"
# the lock screen itself, in a headless sway of its own (never the desktop):
# it locks, draws, shows the prompt on a key, opens with pam_permit, stays
# locked with pam_deny, and a second one is refused
ss_lock() {
  local bin pamlib sway wtype
  bin=$(readlink -f "/etc/profiles/per-user/$U/bin/forge-lock-run")
  pamlib=$(dirname "$(ldd "$(dirname "$bin")/.forge-lock-run-wrapped" | awk '/libpam.so/ { print $3 }')")/security
  sway=$(nix build --no-link --print-out-paths 'nixpkgs#sway^out' 2>/dev/null) || return 1
  wtype=$(nix build --no-link --print-out-paths 'nixpkgs#wtype^out' 2>/dev/null) || return 1
  asuser bash "$PWD/tests/lock-headless.sh" "$bin" "" "$pamlib" "$sway" "$wtype"
}
check "lock-headless" ss_lock
# the scenes on the desktop (forge-layer-run), also in a headless sway of
# its own: the intro ends by itself, an ASCII wallpaper draws, both ASCII
# wallpaper changes go over and end
ss_layer() {
  local bin sway
  bin=$(readlink -f "/etc/profiles/per-user/$U/bin/forge-layer-run")
  sway=$(nix build --no-link --print-out-paths 'nixpkgs#sway^out' 2>/dev/null) || return 1
  asuser bash "$PWD/tests/layer-headless.sh" "$bin" "$sway"
}
check "layer-headless" ss_layer
check "layer-rules" grep -q 'namespace = "^forge-(intro|asciiwall|walltrans)\$"' "/home/$U/.config/hypr/forge/screensaver.lua"
# the login intro: on by default, can be turned off, skipped right after
# another login
ss_intro() {
  local st
  st=$(mktemp -d)
  chmod 777 "$st"
  asuser env XDG_STATE_HOME="$st" forge-screensaver intro status | grep -qx on || return 1
  asuser env XDG_STATE_HOME="$st" forge-screensaver intro off
  asuser env XDG_STATE_HOME="$st" forge-screensaver intro status | grep -qx off || return 1
  asuser env XDG_STATE_HOME="$st" forge-screensaver intro on
  # a session that ended just now: no intro, nothing started
  asuser env XDG_STATE_HOME="$st" forge-screensaver intro --bye
  asuser env XDG_STATE_HOME="$st" WAYLAND_DISPLAY=none forge-screensaver intro
  sleep 0.3
  ! pgrep -u "$U" -f 'forge-layer-run intro' >/dev/null
  local rc=$?
  rm -rf "$st"
  return $rc
}
check "intro-switch-and-skip" ss_intro
check "intro-at-login" grep -q 'forge-screensaver intro' "/home/$U/.config/hypr/forge/screensaver.lua"
# the ASCII wallpapers: every one has its poster and a scene that exists
ss_walls() {
  local d="/home/$U/Pictures/Wallpapers-Animated/ASCII" f e n=0
  for f in "$d"/*.ascii; do
    [ -s "${f%.ascii}.jpg" ] || return 1
    e=$(sed -n 's/^effect=//p' "$f")
    asuser forge-screensaver-run list | grep -q "^$e " || return 1
    n=$((n + 1))
  done
  [ "$n" -ge 21 ]
}
check "ascii-wallpapers" ss_walls
# the ASCII transition is off unless chosen: then forge-walltrans is just
# the command it was given
ss_walltrans_off() {
  [ "$(asuser env XDG_CONFIG_HOME=/nonexistent forge-walltrans echo plain)" = plain ]
}
check "walltrans-off-passes-through" ss_walltrans_off
check "walltrans-in-hyde" grep -q 'forge-walltrans awww img' "/home/$U/.local/lib/hyde/wallpaper.awww.sh"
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
