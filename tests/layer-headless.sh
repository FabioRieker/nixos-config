# Headless checks of forge-layer-run in its own sway: the intro ends by
# itself, a wallpaper draws, a wallpaper change goes over and ends.
# usage: layer-headless.sh BIN SWAY GRIM|"" OUTDIR|"" [WxH]
set -u
BIN=$1 SWAY=$2 GRIM=${3:-} OUT=${4:-} RES=${5:-1720x720}
T=$(mktemp -d); chmod 700 "$T"; : >"$T/sway.conf"
E="env -i HOME=$T XDG_RUNTIME_DIR=$T PATH=/etc/profiles/per-user/elseto/bin:/run/current-system/sw/bin"
fails=0
# sway is a wrapper: stop the compositor itself (only this test's, by its folder)
stop_sway() { pkill -u "$(id -u)" -f "$T/sway.conf"; sleep 0.3; }
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
shot() { [ -n "$GRIM" ] && $E WAYLAND_DISPLAY=wayland-1 "$GRIM/bin/grim" "$OUT/$1.png" 2>/dev/null; }
$E WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_HEADLESS_OUTPUTS=1 WLR_LIBINPUT_NO_DEVICES=1 "$SWAY/bin/sway" -c "$T/sway.conf" >/dev/null 2>&1 &
SP=$!
for _ in $(seq 50); do [ -S "$T/wayland-1" ] && break; sleep 0.1; done
$E WAYLAND_DISPLAY=wayland-1 SWAYSOCK=$(ls "$T"/sway-ipc.* | head -1) "$SWAY/bin/swaymsg" output HEADLESS-1 resolution "$RES" bg '#336699' solid_color >/dev/null 2>&1
W=${RES%x*} H=${RES#*x}
F=${FORGE_SCREENSAVER_FONT:-}
L() { # LOG ARGS...: start it in the background, its pid in P
  local log=$1
  shift
  $E WAYLAND_DISPLAY=wayland-1 ${F:+FORGE_SCREENSAVER_FONT=$F} FORGE_LAYER_READY="$T/ready" "$BIN" "$@" 2>"$log" &
  P=$!
}

# intro: ready, ends by itself in ~2.5 s
rm -f "$T/ready"
t0=$(date +%s%N)
L "$T/intro.log" intro --effect disolver --seconds 2
sleep 0.5; shot intro-0.5
sleep 0.8; shot intro-1.3
sleep 0.9; shot intro-2.2
wait $P; rc=$?
t=$((($(date +%s%N) - t0) / 1000000))
[ -e "$T/ready" ] && [ $rc -eq 0 ] && [ $t -lt 3500 ] && ok "intro (${t} ms)" || bad "intro rc=$rc ${t}ms $(cat "$T/intro.log")"

# wallpaper: draws and keeps going
rm -f "$T/ready"
L "$T/wall.log" wall --effect aurora --lettering logo --fps 20
sleep 4; shot wall
kill -0 $P 2>/dev/null && [ -e "$T/ready" ] && ok wall || bad "wall $(cat "$T/wall.log")"
kill $P; wait $P 2>/dev/null

# a wallpaper change: ends after the signal
magick -size "${W}x${H}" gradient:'#203a43-#2c5364' -depth 8 "BGRA:$T/a.raw"
magick -size "${W}x${H}" plasma:'#a0522d-#f4a460' -depth 8 "BGRA:$T/b.raw" 2>/dev/null || magick -size "${W}x${H}" gradient:'#a0522d-#f4a460' -depth 8 "BGRA:$T/b.raw"
for st in grano barrido; do
  rm -f "$T/ready"
  L "$T/trans.log" trans --from "$T/a.raw" --to "$T/b.raw" --size "$RES" --style $st --seconds 0.8
  for _ in $(seq 40); do [ -e "$T/ready" ] && break; sleep 0.05; done
  sleep 0.35; shot "trans-$st"
  sleep 0.7
  kill -USR1 $P 2>/dev/null
  for _ in $(seq 20); do kill -0 $P 2>/dev/null || break; sleep 0.05; done
  if kill -0 $P 2>/dev/null; then bad "trans-$st still running"; kill -9 $P; else wait $P; rc=$?; [ $rc -eq 0 ] && ok "trans-$st ($(tr "\n" " " <"$T/trans.log"))" || bad "trans-$st rc=$rc $(cat "$T/trans.log")"; fi
done
stop_sway; rm -rf "$T"
echo "$fails failed"
[ $fails -eq 0 ]
