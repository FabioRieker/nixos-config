# forge-shot: screenshots and screen recording.
#
#   forge-shot area     pick an area or window, annotate it in satty; the
#                       result is copied and saved (SUPER+SHIFT+S)
#   forge-shot full     the whole screen, copied and saved (Print)
#   forge-shot record   start/stop recording an area, or the screen if the
#                       selection is cancelled (SUPER+ALT+R); a 3-2-1 count
#                       first (Escape cancels); NVENC when the GPU has it
#   forge-shot stop     stop the recording (notification button, control
#                       centre); forge-shot click: the bar's red dot
#   forge-shot gif      turn the latest recording into a GIF next to it
#
# Pictures go to ~/Pictures/Screenshots, videos to ~/Videos/Recordings.
# While recording, the bar's red dot shows the elapsed time.

shots="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Screenshots"
videos="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Recordings"
state="${XDG_RUNTIME_DIR:-/tmp}/forge-record"
stamp() { date +%Y-%m-%d_%H-%M-%S; }
count="${XDG_RUNTIME_DIR:-/tmp}/forge-record-count"
mkdir -p "$shots" "$videos"

recording() { [ -s "$state" ] && kill -0 "$(head -1 "$state")" 2>/dev/null; }

close_note() {
  local id
  id=$(head -1 "$state.note" 2>/dev/null)
  [ -n "$id" ] && gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null 2>&1
  rm -f "$state.note"
}

stop_rec() {
  local pid out
  pid=$(head -1 "$state")
  out=$(sed -n 2p "$state")
  kill -INT "$pid" 2>/dev/null
  for _ in $(seq 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  rm -f "$state"
  close_note
  forge-sound rec-stop
  pkill -USR1 -f 'forge-status rec' 2>/dev/null
  (
    a=$(notify-send -a Recording -i video-x-generic -A play=Play -A folder="Open folder" -A delete=Delete \
      "Recording saved" "$(basename "$out")")
    case "$a" in
      play) xdg-open "$out" ;;
      folder) xdg-open "$(dirname "$out")" ;;
      delete) rm -f "$out" && notify-send -a Recording "Recording deleted" ;;
    esac
  ) >/dev/null 2>&1 &
}

case "${1:-}" in
  area)
    geo=$(slurp -d 2>/dev/null) || exit 0
    out="$shots/shot_$(stamp).png"
    raw=$(mktemp --suffix=.png)
    grim -g "$geo" "$raw" || { rm -f "$raw"; exit 1; }
    # the block flash (forge-shotfx) once the picture is taken: never in it
    command -v forge-shotfx >/dev/null && forge-shotfx flash "$geo"
    satty --filename "$raw" --output-filename "$out" \
      --early-exit --copy-command wl-copy --actions-on-enter save-to-clipboard,save-to-file \
      --save-after-copy --initial-tool brush >/dev/null 2>&1
    rm -f "$raw"
    [ -f "$out" ] && command -v forge-shotfx >/dev/null && forge-shotfx notify "$out"
    ;;
  full)
    out="$shots/shot_$(stamp).png"
    grim "$out" || exit 1
    if command -v forge-shotfx >/dev/null; then
      # the flash after the picture, the notification with a block thumbnail
      forge-shotfx flash
      wl-copy <"$out" && forge-sound capture
      forge-shotfx notify "$out"
    else
      wl-copy <"$out" && forge-sound capture &&
        notify-send -a Screenshot -i "$out" "Screenshot saved" "Copied, and saved to Screenshots"
    fi
    ;;
  record)
    # one key starts and stops (SUPER+ALT+R); a start counts down 3-2-1
    # first, and Escape during the count cancels it
    if recording; then stop_rec; exit 0; fi
    [ -e "$count" ] && exit 0
    geo=$(slurp -d 2>/dev/null) || geo=""
    touch "$count"
    hyprctl dispatch 'hl.dsp.submap("forgerec")' >/dev/null 2>&1
    for n in 3 2 1; do
      [ -e "$count" ] || break
      forge-osd message media-record "Recording in $n   (Esc cancels)"
      sleep 1
    done
    hyprctl dispatch 'hl.dsp.submap("reset")' >/dev/null 2>&1
    if [ ! -e "$count" ]; then
      forge-osd message media-record "Recording cancelled"
      exit 0
    fi
    rm -f "$count"
    out="$videos/rec_$(stamp).mp4"
    codec=libx264
    ffmpeg -hide_banner -encoders 2>/dev/null | grep -q h264_nvenc && codec=h264_nvenc
    args=(-c "$codec" -f "$out")
    [ -n "$geo" ] && args+=(-g "$geo")
    setsid -f wf-recorder "${args[@]}" >/dev/null 2>&1
    sleep 0.3
    pid=$(pgrep -nx wf-recorder)
    printf '%s\n%s\n%s\n' "$pid" "$out" "$(date +%s)" >"$state"
    pkill -USR1 -f 'forge-status rec' 2>/dev/null
    forge-sound rec-start
    # a notification that stays while recording, with a Stop button
    (
      a=$(notify-send -a Recording -u critical -i media-record -p -A stop=Stop \
        "Recording the screen" "Stop: this button, the red dot in the bar or SUPER+ALT+R" | tee "$state.note" | tail -1)
      [ "$a" = stop ] && "$0" stop
    ) >/dev/null 2>&1 &
    ;;
  stop) recording && stop_rec ;;
  cancel) rm -f "$count" ;;
  click)
    # the bar's red dot: stops our recording, otherwise opens OBS
    if recording; then stop_rec; else setsid -f obs >/dev/null 2>&1; fi
    ;;
  gif)
    last=$(ls -t "$videos"/*.mp4 2>/dev/null | head -1)
    [ -n "$last" ] || { notify-send -a Recording "No recording yet"; exit 1; }
    gif="${last%.mp4}.gif"
    ffmpeg -y -loglevel error -i "$last" \
      -vf "fps=15,scale=960:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse" "$gif" &&
      notify-send -a Recording "GIF saved" "$(basename "$gif")"
    ;;
  *) echo "usage: forge-shot area|full|record|stop|cancel|click|gif" >&2; exit 2 ;;
esac
