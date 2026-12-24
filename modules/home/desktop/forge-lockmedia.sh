# forge-lockmedia: the lock screen's media card. Prints the path of a picture
# for hyprlock's image widget (reload_cmd, every 2 s): while a player is
# playing, a glass card with the album art, title and artist in the bar's
# palette; otherwise a transparent pixel. The card is drawn once per song.

dir="${XDG_RUNTIME_DIR:-/tmp}/forge-lock"
mkdir -p "$dir"
none="$dir/none.png"
[ -s "$none" ] || magick -size 1x1 xc:none "$none"

player=""
for p in $(playerctl -l 2>/dev/null); do
    if [ "$(playerctl -p "$p" status 2>/dev/null)" = Playing ]; then
        player=$p
        break
    fi
done
[ -n "$player" ] || { echo "$none"; exit 0; }

meta=$(playerctl -p "$player" metadata --format '{{mpris:artUrl}}'$'\t''{{xesam:title}}'$'\t''{{artist}}' 2>/dev/null)
IFS=$'\t' read -r art title artist <<<"$meta"
[ -n "$title" ] || { echo "$none"; exit 0; }

key=$(printf '%s' "$meta" | md5sum | cut -c1-12)
out="$dir/card-$key.png"
if [ -s "$out" ]; then
    echo "$out"
    exit 0
fi
rm -f "$dir"/card-*.png "$dir"/art*

# the bar's palette (forge-contrast writes it with every wallpaper)
rgb() { sed -n "s/^\$$1: rgb(\([0-9, ]*\));/\1/p" "$HOME/.config/eww/colors.scss" 2>/dev/null | tr -d ' '; }
bg=$(rgb bg)
fg=$(rgb fg)
[ -n "$bg" ] || bg=30,30,46
[ -n "$fg" ] || fg=235,235,245

# album art: a local file or a download (players give either)
src=""
case "$art" in
file://*) src=$(printf '%b' "$(printf '%s' "${art#file://}" | sed 's/%\([0-9A-Fa-f][0-9A-Fa-f]\)/\\x\1/g')") ;;
http*) curl -Lsf -m 3 -o "$dir/art.src" "$art" && src="$dir/art.src" ;;
esac

font=$(fc-match -f '%{file}' Cantarell)
short() {
    local s=$1 n=$2
    [ "${#s}" -gt "$n" ] && s="${s:0:$((n - 1))}…"
    s=${s//%/%%}
    printf '%s' "${s/#@/ @}"
}

# the same glass as the control centre: the panel colour at 0.6 with a
# hairline, radius 18; the title in the text colour, the artist dimmed
W=640 H=152 A=112
x=$((20 + A + 22))
mask=(\( -size ${A}x${A} xc:none -fill white -draw "roundrectangle 0,0 $((A - 1)),$((A - 1)) 14,14" \) -compose DstIn -composite)
if [ -z "$src" ] || ! magick "$src[0]" -resize ${A}x${A}^ -gravity center -extent ${A}x${A} \
    "${mask[@]}" "$dir/art.png" 2>/dev/null; then
    # no cover: a music note on a lighter tile
    magick -size ${A}x${A} xc:"rgba($fg,0.12)" "${mask[@]}" \
        -font "$(fc-match -f '%{file}' 'Symbols Nerd Font Mono')" -pointsize 54 \
        -fill "rgba($fg,0.85)" -gravity center -annotate +0+0 $'\U000f075a' "$dir/art.png"
fi

magick -size ${W}x${H} xc:none \
    -fill "rgba($bg,0.6)" -stroke "rgba($fg,0.16)" -strokewidth 1.5 \
    -draw "roundrectangle 1,1 $((W - 2)),$((H - 2)) 18,18" -stroke none \
    "$dir/art.png" -geometry +20+20 -compose over -composite \
    -font "$font" -gravity NorthWest \
    -fill "rgb($fg)" -pointsize 30 -annotate +$x+36 "$(short "$title" 28)" \
    -fill "rgba($fg,0.72)" -pointsize 24 -annotate +$x+84 "$(short "$artist" 34)" \
    "$out.tmp.png" && mv -f "$out.tmp.png" "$out"
if [ -s "$out" ]; then echo "$out"; else echo "$none"; fi
