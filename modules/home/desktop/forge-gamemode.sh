# forge-gamemode: a lean desktop for games.
#
#   forge-gamemode on|off|toggle   by hand (SUPER+F1, the control centre)
#   forge-gamemode auto-on|auto-off  from gamemoded's start/end hooks and from
#                                  `watch`; auto-off never undoes a manual on
#   forge-gamemode watch           follows Hyprland: a Steam game or gamescope
#                                  going fullscreen turns it on, closing
#                                  that window turns it off
#   forge-gamemode status          prints on or off
#   forge-gamemode hud             show or hide MangoHud in the game (SUPER+SHIFT+F1)
#
# On: no animations, blur, shadows, rounding or gaps, the animated wallpaper
# paused (forge-wallpause, unless turned off in the wallpaper settings), notifications held back (do not disturb). Off: Hyprland reloads its
# config, which restores every one of those exactly, and do not disturb goes
# back to what it was. The CPU governor is not touched: in this VM there is
# no cpufreq driver, and gamemoded already renices the game.

dir="${XDG_RUNTIME_DIR:-/tmp}/forge"
lock="$dir/gamemode"
mkdir -p "$dir"

lean() {
  hyprctl eval 'hl.config({ animations = { enabled = false }, general = { gaps_in = 0, gaps_out = 0, border_size = 1 }, decoration = { rounding = 0, dim_inactive = false, blur = { enabled = false }, shadow = { enabled = false } } })' >/dev/null
}

on() {
  [ -e "$lock" ] && { [ "$1" = manual ] && echo manual >"$lock"; return; }
  dnd=$(swaync-client -D 2>/dev/null)
  echo "$1" >"$lock"
  echo "${dnd:-false}" >"$lock.dnd"
  lean
  swaync-client -dn >/dev/null 2>&1
  forge-wallpause check 2>/dev/null
  notify
  forge-osd message input-gaming "Game mode on"
}

off() {
  [ -e "$lock" ] || return
  [ "$1" = auto ] && [ "$(cat "$lock")" = manual ] && return
  rm -f "$lock"
  hyprctl reload >/dev/null
  [ "$(cat "$lock.dnd" 2>/dev/null)" = true ] || swaync-client -df >/dev/null 2>&1
  rm -f "$lock.dnd"
  forge-wallpause check 2>/dev/null
  notify
  forge-osd message input-gaming "Game mode off"
}

notify() {
  pkill -USR1 -f 'forge-status game' 2>/dev/null
  eww -c "${XDG_CONFIG_HOME:-$HOME/.config}/eww" update game="$([ -e "$lock" ] && echo true || echo false)" >/dev/null 2>&1
}

# Only windows that are certainly games: Steam games and gamescope. Wine
# windows (.exe) are left out on purpose, since launchers such as Epic or
# GOG also go fullscreen; games started from Lutris or Heroic turn game
# mode on through gamemoded's start hook instead.
is_game() { [[ "$1" =~ ^steam_app_[0-9]+$|^gamescope$ ]]; }

watch() {
  # One watcher per session.
  exec 9>"$dir/gamemode.watch"
  flock -n 9 || exit 0
  local sock="${XDG_RUNTIME_DIR}/hypr/${HYPRLAND_INSTANCE_SIGNATURE}/.socket2.sock" game=""
  socat -U - "UNIX-CONNECT:$sock" | while IFS= read -r ev; do
    case "$ev" in
      fullscreen\>\>1)
        # one query, so class and address come from the same window
        read -r cls addr < <(hyprctl -j activewindow | jq -r '"\(.class // "-") \(.address // "-")"')
        if is_game "$cls"; then game="${addr#0x}"; on auto; fi
        ;;
      closewindow\>\>*)
        if [ -n "$game" ] && [ "${ev#closewindow>>}" = "$game" ]; then game=""; off auto; fi
        ;;
    esac
  done
}

case "${1:-}" in
  on) on manual ;;
  off) off manual ;;
  toggle) if [ -e "$lock" ]; then off manual; else on manual; fi ;;
  auto-on) on auto ;;
  auto-off) off auto ;;
  reapply) [ -e "$lock" ] && lean ;;
  hud)
    # show or hide MangoHud in the running game (its socket, see mangohud.nix)
    if mangohudctl toggle no_display >/dev/null 2>&1; then
      forge-osd message input-gaming "Performance overlay"
    else
      forge-osd message input-gaming "No game with MangoHud running"
    fi
    ;;
  watch) watch ;;
  status) [ -e "$lock" ] && echo on || echo off ;;
  *) echo "usage: forge-gamemode on|off|toggle|status|watch" >&2; exit 2 ;;
esac
