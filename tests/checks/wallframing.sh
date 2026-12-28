# shellcheck shell=bash
# --- wallpaper framing: forge-wallscale's cut, run on made-up pictures ---
# Nothing reaches the screen: the copies go to a temporary folder.
# A gradient runs along the side that does not fit (top to bottom for 16:9
# and portrait, left to right for 32:9); cut evenly around the centre, the
# two edges of the copy are equally far from the middle grey.
wf_dir=$(mktemp -d)
chmod 777 "$wf_dir"
wf_make() { # NAME WxH AXIS
  local w=${2%x*} h=${2#*x}
  if [ "$3" = v ]; then
    asuser magick -size "${w}x${h}" gradient:black-white "$wf_dir/$1.png"
  else
    asuser magick -size "${h}x${w}" gradient:black-white -rotate -90 "$wf_dir/$1.png"
  fi
}
# mean of the first and of the last row (v) or column (h), 0..1
wf_edges() { # FILE AXIS
  if [ "$2" = v ]; then
    asuser magick "$1" \( -clone 0 -crop x1+0+0 \) \( -clone 0 -gravity south -crop x1+0+0 \) -delete 0 -format '%[fx:mean] ' info:
  else
    asuser magick "$1" \( -clone 0 -crop 1x+0+0 \) \( -clone 0 -gravity east -crop 1x+0+0 \) -delete 0 -format '%[fx:mean] ' info:
  fi
}
wf_centred() { # NAME WxH AXIS [MODE X Y ZOOM]
  local out="$wf_dir/$1-out.jpg" n="$1" sz="$2" axis="$3"
  shift 3
  wf_make "$n" "$sz" "$axis" &&
    asuser forge-wallscale frame "$wf_dir/$n.png" "$out" 3440x1440 "$@" &&
    [ "$(asuser magick identify -format '%wx%h' "$out")" = 3440x1440 ] &&
    wf_edges "$out" "$axis" | awk '{ d = $1 + $2 - 1; exit !(d < 0.02 && d > -0.02) }'
}
check "wallframe-16x9-centred" wf_centred s169 1920x1080 v
check "wallframe-21x9-whole" wf_centred s219 3440x1440 v
check "wallframe-32x9-centred" wf_centred s329 5120x1440 h
check "wallframe-portrait-centred" wf_centred port 1080x1920 v
# framed by hand: the top edge of a 16:9 picture (a black row on top)
wf_top() {
  asuser forge-wallscale frame "$wf_dir/s169.png" "$wf_dir/top.jpg" 3440x1440 fill 0.5 0 1 &&
    asuser magick "$wf_dir/top.jpg" -crop x1+0+0 -format "%[fx:mean]" info: | awk "{ exit !(\$1 < 0.01) }"
}
check "wallframe-top" wf_top
# fit: the whole portrait picture over its blurred copy, at screen size
wf_fit() {
  asuser forge-wallscale frame "$wf_dir/port.png" "$wf_dir/fit.jpg" 3440x1440 fit 0.5 0.5 1 &&
    [ "$(asuser magick identify -format "%wx%h" "$wf_dir/fit.jpg")" = 3440x1440 ]
}
check "wallframe-fit" wf_fit
# a saved framing is read back (other keys ignored), junk gives the default
wf_adjust() {
  printf "mode=fit x=0.2 y=0.9 zoom=1.5 other=1\t/a b.jpg\nmode=bogus x=7\t/c.jpg\n" >"$wf_dir/adj" &&
    chmod 644 "$wf_dir/adj" &&
    [ "$(asuser env FORGE_WALL_ADJUST="$wf_dir/adj" forge-wallscale adjust "/a b.jpg")" = "fit 0.200 0.900 1.500" ] &&
    [ "$(asuser env FORGE_WALL_ADJUST="$wf_dir/adj" forge-wallscale adjust /c.jpg)" = "fill 0.500 0.500 1.000" ]
}
check "wallframe-adjust-file" wf_adjust
rm -rf "$wf_dir"
