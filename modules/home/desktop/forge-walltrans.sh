#!/usr/bin/env bash
# forge-walltrans: the ASCII wallpaper change (wallpaper settings, "ASCII
# transition", off by default).
#
#   forge-walltrans awww img NEW [awww options...]
#
# HyDE's wallpaper script runs awww through this. With the ASCII transition
# off (or anything missing) it is just the awww command. With it on, a
# layer of its own (forge-layer-run trans) shows the old picture, awww puts
# the new one underneath at once, and the layer goes over to it in one of
# two clean ways (~0.8 s, the transition length setting):
#   grano    the picture dissolves softly through a sparse grain of fine
#            dots (the default)
#   barrido  a soft slanted line sweeps across, trailing fine characters
set -u

conf="${XDG_CONFIG_HOME:-$HOME/.config}/forge/wallpaper.toml"
get() { sed -n "s/^$1[[:space:]]*=[[:space:]]*\"\{0,1\}\([^\"#[:space:]]*\).*/\1/p" "$conf" 2>/dev/null | head -1; }

[ "$(get ascii_transition)" = true ] || exec "$@"
[ "${1:-}" = awww ] && [ "${2:-}" = img ] && [ -f "${3:-}" ] || exec "$@"
new=$3

# what is on screen now: the screen, its size and the picture
read -r mon size old < <(awww query 2>/dev/null | sed -n 's/^[^A-Za-z0-9]*\([^:]*\): \([0-9]*x[0-9]*\),.*image: \(.*\)$/\1 \2 \3/p' | head -1)
[ -n "${old:-}" ] && [ -f "$old" ] && [ "$old" != "$new" ] || exec "$@"

dir="${XDG_RUNTIME_DIR:-/tmp}/forge/walltrans"
mkdir -p "$dir"
exec 8>"$dir.lock"
flock -n 8 || exec "$@"
# both pictures as raw pixels at the screen's size (they are the cut copies
# awww shows, so normally already that size)
magick "$old" -resize "${size}^" -gravity center -extent "$size" -depth 8 "BGRA:$dir/from.raw" 2>/dev/null &
a=$!
magick "$new" -resize "${size}^" -gravity center -extent "$size" -depth 8 "BGRA:$dir/to.raw" 2>/dev/null &
b=$!
wait "$a" && wait "$b" || exec "$@"

style=$(get ascii_transition_style)
[ "$style" = barrido ] || style=grano
dur=$(get duration)
rm -f "$dir/ready"
FORGE_LAYER_READY="$dir/ready" forge-layer-run trans --from "$dir/from.raw" --to "$dir/to.raw" --size "$size" \
  --style "$style" --seconds "${dur:-0.8}" --output "$mon" >/dev/null 2>&1 </dev/null &
pid=$!
for _ in $(seq 30); do
  [ -e "$dir/ready" ] && break
  kill -0 "$pid" 2>/dev/null || break
  sleep 0.02
done
if [ ! -e "$dir/ready" ]; then
  kill "$pid" 2>/dev/null
  rm -f "$dir/from.raw" "$dir/to.raw"
  exec "$@"
fi

# the new picture straight under the layer, no transition of awww's own
args=("$@")
for i in "${!args[@]}"; do
  case "${args[$i]}" in
    --transition-type | -t) args[i + 1]=none ;;
  esac
done
"${args[@]}"
rc=$?
kill -USR1 "$pid" 2>/dev/null
# the layer has the pictures in memory and goes by itself when it is over
rm -f "$dir/from.raw" "$dir/to.raw"
exit "$rc"
