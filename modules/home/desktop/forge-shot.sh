# forge-shot: screenshots and screen recording.
#
#   forge-shot area     pick an area or window, annotate it in satty; the
#                       result is copied and saved (SUPER+SHIFT+S)
#   forge-shot full     the whole screen, copied and saved (Print)
#   forge-shot record   start/stop recording an area, or the screen if the
#                       selection is cancelled (SUPER+SHIFT+R); NVENC when the
#                       GPU has it
#   forge-shot gif      turn the latest recording into a GIF next to it
#
# Pictures go to ~/Pictures/Screenshots, videos to ~/Videos/Recordings.
# While recording, the bar's red dot shows the elapsed time.

shots="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Screenshots"
videos="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Recordings"
state="${XDG_RUNTIME_DIR:-/tmp}/forge-record"
stamp() { date +%Y-%m-%d_%H-%M-%S; }
mkdir -p "$shots" "$videos"

case "${1:-}" in
  area)
    geo=$(slurp -d 2>/dev/null) || exit 0
    out="$shots/shot_$(stamp).png"
    grim -g "$geo" - | satty --filename - --output-filename "$out" \
      --early-exit --copy-command wl-copy --actions-on-enter save-to-clipboard,save-to-file \
      --save-after-copy --initial-tool brush >/dev/null 2>&1
    ;;
  full)
    out="$shots/shot_$(stamp).png"
    grim "$out" && wl-copy <"$out" &&
      notify-send -a Screenshot -i "$out" "Screenshot saved" "Copied, and saved to Screenshots"
    ;;
  record)
    if [ -s "$state" ] && kill -0 "$(head -1 "$state")" 2>/dev/null; then
      kill -INT "$(head -1 "$state")"
      out=$(sed -n 2p "$state")
      rm -f "$state"
      notify-send -a Recording "Recording saved" "$(basename "$out")"
      exit 0
    fi
    geo=$(slurp -d 2>/dev/null) || geo=""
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
    ;;
  gif)
    last=$(ls -t "$videos"/*.mp4 2>/dev/null | head -1)
    [ -n "$last" ] || { notify-send -a Recording "No recording yet"; exit 1; }
    gif="${last%.mp4}.gif"
    ffmpeg -y -loglevel error -i "$last" \
      -vf "fps=15,scale=960:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse" "$gif" &&
      notify-send -a Recording "GIF saved" "$(basename "$gif")"
    ;;
  *) echo "usage: forge-shot area|full|record|gif" >&2; exit 2 ;;
esac
