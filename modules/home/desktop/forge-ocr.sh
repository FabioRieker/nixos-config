# forge-ocr: text from the screen (SUPER+SHIFT+T). Pick an area; its text
# (English and Spanish) goes to the clipboard and a notification shows how
# it starts.

geo=$(slurp -d 2>/dev/null) || exit 0
text=$(grim -g "$geo" - | tesseract stdin stdout -l eng+spa --psm 6 2>/dev/null | sed -e 's/[[:space:]]*$//' -e '/./,$!d')
if [ -z "$text" ]; then
  notify-send -a "Text from screen" -i edit-find "No text found" "Try a larger or sharper area"
  exit 0
fi
printf '%s' "$text" | wl-copy
forge-sound capture
notify-send -a "Text from screen" -i edit-copy "Text copied" "$(printf '%s' "$text" | tr '\n' ' ' | cut -c1-120)"
