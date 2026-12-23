# forge-crossfade: change the desktop's colours behind a still picture of the
# screen, then fade that picture out, so a new palette arrives as one smooth
# cross-fade instead of the bar, dock, popovers and borders each snapping at a
# different moment.
#
#   forge-crossfade run CMD...   hold, run CMD, wait for the desktop to
#                                settle, then fade
#   forge-crossfade hold | release
#
# Nothing happens in game mode (no screen grab while a game runs). The
# picture never blocks input, and gives up by itself after a few seconds.

dir="${XDG_RUNTIME_DIR:-/tmp}/forge"
pidf="$dir/crossfade.pid"
ready="$dir/crossfade.ready"
mkdir -p "$dir"

alive() { [ -s "$pidf" ] && kill -0 "$(cat "$pidf")" 2>/dev/null; }

hold() {
  [ -e "$dir/gamemode" ] && return 1
  alive && kill -USR1 "$(cat "$pidf")" 2>/dev/null
  rm -f "$ready"
  local args=() mon
  for mon in $(hyprctl -j monitors | jq -r '.[].name'); do
    grim -l 0 -o "$mon" "$dir/crossfade-$mon.png" 2>/dev/null && args+=("$mon=$dir/crossfade-$mon.png")
  done
  [ "${#args[@]}" -gt 0 ] || return 1
  setsid forge-crossfade-view "$ready" "${args[@]}" >/dev/null 2>&1 &
  echo $! >"$pidf"
  # until the picture is really on screen (at most half a second)
  for _ in $(seq 25); do [ -e "$ready" ] && break; sleep 0.02; done
  return 0
}

settle() {
  # The colour hooks finish in the background: the bar's contrast pass, the
  # dock and the on-screen indicators restarting. Wait for them (at most
  # 1.5 s), then two frames for the bar to draw its new style.
  local i
  for i in $(seq 75); do
    pgrep -f 'forge-contrast --eww' >/dev/null || pgrep -f 'forge-(dock|osd) restart' >/dev/null || break
    sleep 0.02
  done
  sleep 0.15
}

release() {
  alive && kill -USR1 "$(cat "$pidf")" 2>/dev/null
  rm -f "$pidf" "$dir"/crossfade-*.png
}

case "${1:-}" in
  hold) hold ;;
  release) release ;;
  run)
    shift
    if hold; then
      "$@"
      rc=$?
      settle
      release
      exit "$rc"
    fi
    exec "$@"
    ;;
  *) echo "usage: forge-crossfade run CMD... | hold | release" >&2; exit 2 ;;
esac
