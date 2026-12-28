# shellcheck shell=bash
# --- the animated wallpaper pauses while it cannot be seen (forge-wallpause) ---
# Made-up Hyprland states and a stand-in player (a copy of sleep named
# mpvpaper): nothing in the session is touched.
wp_dir=$(mktemp -d)
chmod 777 "$wp_dir"
wp_state() { # NAME CLIENTS-JSON [locked|gamemode|off]
  local d="$wp_dir/$1" dpms=true
  mkdir -p "$d"
  [ "${3:-}" = off ] && dpms=false
  printf '[{"name":"DP-1","x":0,"y":0,"width":3440,"height":1440,"scale":1,"dpmsStatus":%s,"activeWorkspace":{"id":1},"specialWorkspace":{"id":0}}]\n' "$dpms" >"$d/monitors.json"
  printf '%s\n' "$2" >"$d/clients.json"
  case "${3:-}" in locked | gamemode) touch "$d/$3" ;; esac
  chmod -R a+rwX "$d"
}
wp_win() { # X Y W H [CLASS] [WORKSPACE]
  printf '{"class":"%s","mapped":true,"hidden":false,"workspace":{"id":%s},"at":[%s,%s],"size":[%s,%s]}' "${5:-kitty}" "${6:-1}" "$1" "$2" "$3" "$4"
}
wp_why() { # NAME [CONFIG DIR] -> reasons on one line
  asuser env FORGE_WALLPAUSE_STATE="$wp_dir/$1" XDG_CONFIG_HOME="${2:-$wp_dir/none}" forge-wallpause why | tr '\n' ' ' | sed 's/ $//'
}
wp_state full "[$(wp_win 0 0 1720 1440),$(wp_win 1720 0 1720 1440)]"
wp_state half "[$(wp_win 0 0 1720 1440)]"
wp_state other-ws "[$(wp_win 0 0 3440 1440 kitty 2)]"
wp_state game "[$(wp_win 100 100 800 600 steam_app_570)]"
wp_state locked "[]" locked
wp_state off "[]" off
check "wallpause-covered" test "$(wp_why full)" = covered
check "wallpause-half-plays" test -z "$(wp_why half)"
check "wallpause-other-workspace-plays" test -z "$(wp_why other-ws)"
check "wallpause-game" test "$(wp_why game)" = game
check "wallpause-locked" test "$(wp_why locked)" = locked
check "wallpause-screen-off" test "$(wp_why off)" = off
# the switches in the wallpaper settings turn the optional reasons off
mkdir -p "$wp_dir/cfg/forge"
printf 'pause_games = false\npause_covered = false\n' >"$wp_dir/cfg/forge/wallpaper.toml"
chmod -R a+rX "$wp_dir/cfg"
check "wallpause-switches-off" test -z "$(wp_why game "$wp_dir/cfg")$(wp_why full "$wp_dir/cfg")"
# a check stops the player while covered and lets it go on once uncovered
wp_player() {
  local d="$wp_dir/full" pid s1 s2
  mkdir -p "$d/bin" && printf '#!/run/current-system/sw/bin/bash\nsleep "$1"\n' >"$d/bin/mpvpaper" && chmod -R a+rwX "$d"
  # (run through bash: /tmp may not allow running files)
  asuser bash -c "setsid bash '$d/bin/mpvpaper' 30 >/dev/null 2>&1 </dev/null & echo \$!" >"$d/pid"
  pid=$(cat "$d/pid")
  sleep 0.2
  asuser env FORGE_WALLPAUSE_STATE="$d" XDG_CONFIG_HOME="$wp_dir/none" forge-wallpause check
  s1=$(awk '{ print $3 }' "/proc/$pid/stat")
  printf '[]\n' >"$d/clients.json"
  asuser env FORGE_WALLPAUSE_STATE="$d" XDG_CONFIG_HOME="$wp_dir/none" forge-wallpause check
  s2=$(awk '{ print $3 }' "/proc/$pid/stat")
  kill -9 "$pid" 2>/dev/null
  [ "$s1" = T ] && [ "$s2" != T ]
}
check "wallpause-stops-player" wp_player
check "wallpause-gamemode-hook" grep -q 'forge-wallpause check' "$(readlink -f "/etc/profiles/per-user/$U/bin/forge-gamemode")"
rm -rf "$wp_dir"
