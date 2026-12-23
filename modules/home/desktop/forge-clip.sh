# forge-clip: clipboard history (cliphist, which HyDE already runs) in the
# forge launcher style: text previews, thumbnails for images, a clear entry.
# Picking an entry copies it back to the clipboard.

theme="${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes/forge-launcher.rasi"
thumbs="${XDG_CACHE_HOME:-$HOME/.cache}/forge/clip"
mkdir -p "$thumbs"
pgrep -u "$USER" -x rofi >/dev/null && { pkill -u "$USER" -x rofi; exit 0; }

clear_label="Clear history"
mapfile -t lines < <(cliphist list 2>/dev/null | head -150)

pick=$(
  {
    printf '%s\0icon\x1fedit-clear-history-symbolic\n' "$clear_label"
    for l in "${lines[@]}"; do
      id="${l%%$'\t'*}"
      text="${l#*$'\t'}"
      if [[ "$text" == "[[ binary data"* ]]; then
        t="$thumbs/$id.png"
        [ -s "$t" ] || cliphist decode <<<"$l" | magick - -thumbnail 128x128 "$t" 2>/dev/null
        printf '%s\0icon\x1f%s\n' "Image  ${text#*binary data }" "$t"
      else
        printf '%s\n' "$(tr '\n\t' '  ' <<<"$text" | cut -c1-110)"
      fi
    done
  } | rofi -dmenu -i -format i -p "Clipboard" -theme "$theme" \
      -theme-str 'window { width: 52em; } listview { lines: 10; } element-icon { size: 2.6em; }'
) || exit 0

if [ "$pick" = 0 ]; then
  cliphist wipe && rm -f "$thumbs"/*.png
  notify-send -a "Clipboard" "History cleared"
  exit 0
fi
cliphist decode <<<"${lines[pick - 1]}" | wl-copy
