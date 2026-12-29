#!/usr/bin/env bash
# forge-wallpause: the animated wallpaper rests while nobody can see it.
#
#   forge-wallpause check   pause or resume the player now
#   forge-wallpause why     print what pauses it now (nothing: it plays)
#   forge-wallpause watch   follow Hyprland and check on every window change,
#                           and every 2 s for the lock screen (one per session)
#
# It pauses (the player is stopped, so it uses no CPU or GPU at all) when:
#   - game mode is on or a Steam game / gamescope window is open
#     (wallpaper.toml: pause_games, on by default)
#   - the windows on the wallpaper's screen cover it entirely
#     (pause_covered, on by default)
#   - the screen is locked or switched off, or the screensaver is on (always)
# A fullscreen window is left to mpvpaper itself (pause_fullscreen,
# forge-wallapply). Game mode calls `check` when it changes.
set -u

conf="${XDG_CONFIG_HOME:-$HOME/.config}/forge/wallpaper.toml"
dir="${XDG_RUNTIME_DIR:-/tmp}/forge"
mkdir -p "$dir"

get() { sed -n "s/^$1[[:space:]]*=[[:space:]]*\"\{0,1\}\([^\"#[:space:]]*\).*/\1/p" "$conf" 2>/dev/null | head -1; }
# FORGE_WALLPAUSE_STATE (tests) replaces the live session with a folder:
# monitors.json and clients.json (hyprctl -j), "locked" and "gamemode"
# files, a "screensaver" file, and bin/mpvpaper (or bin/forge-layer-run)
# standing in for the player.
st="${FORGE_WALLPAUSE_STATE:-}"
[ -n "$st" ] && dir="$st"
# (an ASCII wallpaper, forge-layer-run wall, rests the same way)
players() { pgrep -u "$(id -u)" -f "${st:+$st}/bin/mpvpaper( |\$)|${st:+$st/bin/}forge-layer-run wall "; }

# The reasons, one word each.
why() {
  local mons clients
  if [ -n "$st" ]; then
    mons=$(cat "$st/monitors.json") clients=$(cat "$st/clients.json")
  else
    mons=$(hyprctl -j monitors 2>/dev/null) || return 0
    clients=$(hyprctl -j clients 2>/dev/null) || clients='[]'
  fi
  if { [ -n "$st" ] && [ -e "$st/locked" ]; } || { [ -z "$st" ] && pgrep -u "$(id -u)" -f '/bin/hyprlock( |$)|hyprlock-wrapped|forge-lock-run' >/dev/null; }; then
    echo locked
  fi
  if { [ -n "$st" ] && [ -e "$st/screensaver" ]; } || { [ -z "$st" ] && [ -e "$dir/screensaver" ]; }; then
    echo screensaver
  fi
  if [ "$(get pause_games)" != false ]; then
    if { [ -n "$st" ] && [ -e "$st/gamemode" ]; } || { [ -z "$st" ] && [ -e "$dir/gamemode" ]; } ||
      jq -e 'any(.[]; (.class // "") | test("^steam_app_[0-9]+$|^gamescope$"))' <<<"$clients" >/dev/null; then
      echo game
    fi
  fi
  # the main screen (where the video plays, forge-wallapply): switched off,
  # or every point of it under a window of its visible workspaces
  jq -r --argjson cl "$clients" --arg cover "$(get pause_covered)" '
    ([.[] | select(.name != "FALLBACK" and .x == 0 and .y == 0)][0] // [.[] | select(.name != "FALLBACK")][0]) as $m
    | if $m == null then empty
      elif ($m.dpmsStatus == false) then "off"
      elif $cover == "false" then empty
      else
        [$m.activeWorkspace.id, ($m.specialWorkspace.id // 0)] as $ws
        | [$cl[] | select(.mapped and (.hidden | not) and (.workspace.id as $w | $ws | index($w)))
            | {x: (.at[0] - $m.x), y: (.at[1] - $m.y), w: .size[0], h: .size[1]}] as $wins
        | ($m.width / $m.scale) as $W | ($m.height / $m.scale) as $H
        # 24 x 10 sample points over the screen, gaps and the bar included:
        # covered only if every one is inside a window
        | if ($wins | length) == 0 then empty
          elif all(range(0; 24) as $i | range(0; 10) as $j
                   | {px: (($i + 0.5) * $W / 24), py: (($j + 0.5) * $H / 10)};
                   . as $p | any($wins[]; $p.px >= .x and $p.px < .x + .w and $p.py >= .y and $p.py < .y + .h))
          then "covered" else empty end
      end' <<<"$mons"
}

check() {
  local p reasons
  p=$(players) || return 0
  reasons=$(why | tr '\n' ' ')
  if [ -n "$reasons" ]; then
    # shellcheck disable=SC2086
    kill -STOP $p 2>/dev/null
    echo "$reasons" >"$dir/wallpause"
  else
    # shellcheck disable=SC2086
    kill -CONT $p 2>/dev/null
    rm -f "$dir/wallpause"
  fi
}

watch() {
  exec 9>"$dir/wallpause.watch"
  flock -n 9 || exit 0
  local sock="${XDG_RUNTIME_DIR}/hypr/${HYPRLAND_INSTANCE_SIGNATURE}/.socket2.sock"
  local dirty=1 last=0 ev rc
  while :; do
    # events that can change what covers the wallpaper; 0.3 s of quiet
    # (or 1 s of constant change) before checking, and a check every 2 s
    if IFS= read -r -t 0.3 ev; then
      case "$ev" in
        openwindow* | closewindow* | movewindow* | changefloatingmode* | fullscreen* | workspace* | \
          focusedmon* | activespecial* | minimized* | monitoradded* | monitorremoved* | activewindowv2*) dirty=1 ;;
      esac
      [ "$dirty" = 1 ] && [ $((EPOCHSECONDS - last)) -ge 1 ] || continue
    else
      rc=$?
      [ "$rc" -gt 128 ] || exit 1 # Hyprland went away
      [ "$dirty" = 1 ] || [ $((EPOCHSECONDS - last)) -ge 2 ] || continue
    fi
    check
    dirty=0 last=$EPOCHSECONDS
  done < <(socat -U - "UNIX-CONNECT:$sock")
}

case "${1:-}" in
  check) check ;;
  why) why ;;
  watch) watch ;;
  *)
    echo "usage: forge-wallpause check | why | watch" >&2
    exit 2
    ;;
esac
