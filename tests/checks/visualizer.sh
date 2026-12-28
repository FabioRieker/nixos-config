# shellcheck shell=bash
# --- the music spectrum (forge-visualizer): cava drawn in block characters ---
# Fed from a pipe of made-up samples (FORGE_VISUALIZER_FIFO), so no sound
# plays and PipeWire is never touched.
vz_dir=$(mktemp -d)
chmod 777 "$vz_dir"
check "visualizer-bins" asuser sh -c 'command -v forge-visualizer && command -v cava'
check "visualizer-off-by-default" test "$(asuser env XDG_STATE_HOME="$vz_dir/state" forge-visualizer status)" = off
vz_off() { asuser env XDG_STATE_HOME="$vz_dir/state" forge-visualizer why | grep -qx off; }
check "visualizer-rests-when-off" vz_off
check "visualizer-eww-widgets" grep -q 'forge-visualizer listen pop' "/home/$U/.config/eww/eww.yuck"
check "visualizer-with-session" grep -q 'forge-visualizer start' "/home/$U/.config/hypr/forge/desktop.lua"
# A few seconds of a made-up signal through the popover listener: JSON rows of
# block characters, two rows of 36 bars, about 60 a second
vz_run() {
  mkdir -p "$vz_dir/rt/forge" && echo cc >"$vz_dir/rt/forge/pop" && mkfifo "$vz_dir/pcm" && chmod -R a+rwX "$vz_dir"
  asuser sh -c "timeout 6 ffmpeg -loglevel error -re -f lavfi -i 'anoisesrc=c=pink:a=0.8:d=6' -ac 2 -ar 44100 -f s16le -y $vz_dir/pcm" &
  asuser env XDG_RUNTIME_DIR="$vz_dir/rt" FORGE_VISUALIZER_FIFO="$vz_dir/pcm" timeout 4 forge-visualizer listen pop >"$vz_dir/out"
  wait
  local n
  n=$(grep -c '"r":\["' "$vz_dir/out")
  [ "$n" -gt 150 ] && tail -1 "$vz_dir/out" | asuser jq -e '.r | length == 2 and (.[0] | length) == 36' >/dev/null &&
    ! pgrep -u "$U" -f "cava -p $vz_dir" >/dev/null
}
check "visualizer-draws-from-samples" vz_run
rm -rf "$vz_dir"
