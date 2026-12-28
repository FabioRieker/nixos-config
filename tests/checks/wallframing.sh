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
    [ "$(asuser env FORGE_WALL_ADJUST="$wf_dir/adj" forge-wallscale adjust "/a b.jpg")" = "fit 0.200 0.900 1.500 0 0 0 0 none 0 1.00" ] &&
    [ "$(asuser env FORGE_WALL_ADJUST="$wf_dir/adj" forge-wallscale adjust /c.jpg)" = "fill 0.500 0.500 1.000 0 0 0 0 none 0 1.00" ]
}
check "wallframe-adjust-file" wf_adjust

# --- the look (brightness, saturation, blur, tint) on a picture's copy ---
wf_mean() { asuser magick "$1" -format "%[fx:mean]" info:; }
wf_look() {
  asuser magick -size 860x360 xc:"rgb(200,40,40)" "$wf_dir/red.png" &&
    asuser magick -size 860x360 pattern:checkerboard "$wf_dir/check.png" &&
    asuser forge-wallscale frame "$wf_dir/red.png" "$wf_dir/l0.jpg" 860x360 fill 0.5 0.5 1 0 0 0 0 none 0 &&
    asuser forge-wallscale frame "$wf_dir/red.png" "$wf_dir/l1.jpg" 860x360 fill 0.5 0.5 1 30 0 0 0 none 0 &&
    asuser forge-wallscale frame "$wf_dir/red.png" "$wf_dir/l2.jpg" 860x360 fill 0.5 0.5 1 0 0 -100 0 none 0 &&
    asuser forge-wallscale frame "$wf_dir/red.png" "$wf_dir/l3.jpg" 860x360 fill 0.5 0.5 1 0 0 0 0 0000ff 100 &&
    asuser forge-wallscale frame "$wf_dir/check.png" "$wf_dir/l4.jpg" 860x360 fill 0.5 0.5 1 0 0 0 60 none 0 &&
    # brighter
    awk -v a="$(wf_mean "$wf_dir/l0.jpg")" -v b="$(wf_mean "$wf_dir/l1.jpg")" 'BEGIN { exit !(b > a + 0.05) }' &&
    # no saturation: red, green and blue alike
    [ "$(asuser magick "$wf_dir/l2.jpg" -format '%[fx:abs(mean.r-mean.g)<0.02 && abs(mean.g-mean.b)<0.02]' info:)" = 1 ] &&
    # a full blue tint
    [ "$(asuser magick "$wf_dir/l3.jpg" -format '%[fx:mean.b>0.95 && mean.r<0.05]' info:)" = 1 ] &&
    # blurred: the checkerboard turns grey
    awk -v sd="$(asuser magick "$wf_dir/l4.jpg" -format '%[fx:standard_deviation]' info:)" 'BEGIN { exit !(sd < 0.1) }'
}
check "wallframe-look" wf_look

# --- a video: the same settings as mpv options and a shader ---
wf_video_opts() {
  local v="$wf_dir/clip.mp4" o
  asuser ffmpeg -v error -y -f lavfi -i testsrc=s=640x360:d=1 "$v" || return 1
  mkdir -p "$wf_dir/cfg/forge" && chmod -R 777 "$wf_dir/cfg"
  printf 'anim_fps = 30\nanim_hwdec = false\n' >"$wf_dir/cfg/forge/wallpaper.toml"
  printf 'bright=10 sat=-20 blur=20 tint=ff0000 amount=50 speed=0.5\t%s\n' "$v" >"$wf_dir/adjv"
  chmod 644 "$wf_dir/adjv" "$wf_dir/cfg/forge/wallpaper.toml"
  o=$(asuser env XDG_CONFIG_HOME="$wf_dir/cfg" XDG_CACHE_HOME="$wf_dir/cache" FORGE_WALL_ADJUST="$wf_dir/adjv" forge-wallapply --options "$v") || return 1
  for w in panscan=1.0 brightness=10 saturation=-20 speed=0.50 vf=fps=30 hwdec=no; do
    grep -qw -- "$w" <<<"$o" || return 1
  done
  local sh
  sh=$(grep -o 'glsl-shaders=[^ ]*' <<<"$o" | cut -d= -f2)
  [ -s "$sh" ] && grep -q 'forge blur x' "$sh" && grep -q 'forge tint' "$sh" && grep -q 'vec3(1.0000, 0.0000, 0.0000), 0.5000' "$sh" &&
    # nothing set: plain options, hardware decoded, no shader
    o=$(asuser env XDG_CONFIG_HOME="$wf_dir/none" FORGE_WALL_ADJUST=/dev/null forge-wallapply --options "$v") &&
    [ "$o" = "panscan=1.0 hwdec=auto-safe" ]
}
check "wallvideo-options" wf_video_opts
rm -rf "$wf_dir"
