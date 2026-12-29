# forge-shotfx: what a screenshot shows after it is taken (forge-shot).
#
#   forge-shotfx flash [GEOMETRY]   a quick sweep of blocks over the area
#                                   ("X,Y WxH" as slurp gives it; the whole
#                                   screen if none). Runs after the picture
#                                   is saved, so it is never in it.
#   forge-shotfx notify FILE        the notification, with the picture
#                                   redrawn in blocks; Abrir / Carpeta
#   forge-shotfx thumb FILE OUT     only the block thumbnail
case "${1:-}" in
  flash)
    read -r mx my mw mh < <(hyprctl -j monitors 2>/dev/null | jq -r '[.[] | select(.focused)][0] | "\(.x) \(.y) \((.width / .scale) | floor) \((.height / .scale) | floor)"')
    mx=${mx:-0} my=${my:-0} mw=${mw:-1920} mh=${mh:-1080}
    area=""
    if [ -n "${2:-}" ]; then
      # "X,Y WxH" -> pixels from the monitor's corner
      g=${2//[,x]/ }
      read -r gx gy gw gh <<<"$g"
      area="$((gx - mx)),$((gy - my)),$gw,$gh"
    fi
    # its own see-through kitty, the size of the screen, never focused
    setsid -f kitty --class forge-shotfx --title flash --config NONE \
      -o background_opacity=0 -o window_padding_width=0 -o font_family="CaskaydiaCove Nerd Font Mono" -o font_size=12 \
      -o initial_window_width="$mw" -o initial_window_height="$mh" -o remember_window_size=no \
      -o confirm_os_window_close=0 -o enable_audio_bell=no \
      forge-ascii flash ${area:+--area "$area"} >/dev/null 2>&1
    ;;
  thumb)
    forge-ascii thumb "$2" "$3"
    ;;
  notify)
    f=$2
    t="${XDG_CACHE_HOME:-$HOME/.cache}/forge-ascii/shot-thumb.png"
    mkdir -p "$(dirname "$t")"
    icon=$f
    forge-ascii thumb "$f" "$t" 2>/dev/null && icon=$t
    (
      a=$(notify-send -a Screenshot -i "$icon" -h "string:image-path:$icon" -A open=Abrir -A folder=Carpeta \
        "Screenshot saved" "Copied, and saved to Screenshots")
      case "$a" in
        open) xdg-open "$f" ;;
        folder) xdg-open "$(dirname "$f")" ;;
      esac
    ) >/dev/null 2>&1 &
    ;;
  *)
    echo 'uso: forge-shotfx flash [GEOMETRIA] | notify FICHERO | thumb FICHERO SALIDA'
    exit 2
    ;;
esac
