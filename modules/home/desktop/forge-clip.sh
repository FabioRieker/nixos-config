# forge-clip: clipboard history (cliphist, which HyDE already runs) in a
# centred list: the newest entry first and selected, text on one line,
# images as "Image · WxH" with a thumbnail, "Clear history" last.
# Picking an entry copies it back to the clipboard.

theme="${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes/forge-list.rasi"
thumbs="${XDG_CACHE_HOME:-$HOME/.cache}/forge/clip"
mkdir -p "$thumbs"
pgrep -u "$USER" -x rofi >/dev/null && { pkill -u "$USER" -x rofi; exit 0; }

mapfile -t lines < <(cliphist list 2>/dev/null | head -150)

if [ ${#lines[@]} -eq 0 ]; then
  rofi -theme "$theme" -markup -e "<b>Clipboard</b>
Nothing copied yet. Copied text and images show up here."
  exit 0
fi

pick=$(
  {
    for l in "${lines[@]}"; do
      id="${l%%$'\t'*}"
      text="${l#*$'\t'}"
      if [[ "$text" == "[[ binary data"* ]]; then
        # "[[ binary data 6 KiB png 105x69 ]]"
        size=$(grep -oE '[0-9]+x[0-9]+' <<<"$text" | tail -1)
        t="$thumbs/$id.png"
        [ -s "$t" ] || cliphist decode <<<"$l" | magick - -thumbnail 96x96 "$t" 2>/dev/null
        printf '%s\0icon\x1f%s\x1fmeta\x1fimage picture\n' "Image${size:+ · ${size/x/ × }}" "$t"
      else
        printf '%s\n' "$(tr '\n\t' '  ' <<<"$text" | sed 's/  */ /g; s/^ //' | cut -c1-110)"
      fi
    done
    printf '%s\n' "Clear history"
  } | rofi -dmenu -i -format i -p "Clipboard" -theme "$theme" -selected-row 0 \
      -mesg "Enter copy · Esc close" \
      -theme-str "element-icon { size: 2.2em; } listview { scrollbar: $([ ${#lines[@]} -ge 10 ] && echo true || echo false); }"
) || exit 0

if [ "$pick" = "${#lines[@]}" ]; then
  cliphist wipe && rm -f "$thumbs"/*.png
  notify-send -a "Clipboard" "History cleared"
  exit 0
fi
cliphist decode <<<"${lines[pick]}" | wl-copy
