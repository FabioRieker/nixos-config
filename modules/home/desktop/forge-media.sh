# forge-media: the bar's mini-player (MPRIS through playerctl).
#
#   forge-media watch        run by the bar (waybar custom module): follows the
#                            player, keeps the eww pill and its state current
#                            and prints the bar slot the pill sits over
#   forge-media hover WHAT ON  pointer entered/left the pill or its popover
#   forge-media pop          toggle the popover under the pill
#   forge-media pos          position as JSON, polled by eww while open
#
# The pill is an eww layer over the left of the bar (eww can turn the cover
# into a spinning disc, waybar cannot). The bar reserves its place with an
# empty module of the same width, so the pills after it never overlap.

cfg="${XDG_CONFIG_HOME:-$HOME/.config}/eww"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/hyde/forge-media"
mkdir -p "$cache"
e() { eww -c "$cfg" "$@"; }

# Geometry in logical px, matching waybar/forge.jsonc + styles/forge.css:
# margin-left 12 + launcher pill 40 (38 + border) + spacing 8; the pills sit
# 1px below the bar's top (margin-top 8) and are 38 tall.
PILL_X=60
PILL_Y=-39 # layer-shell places it below the bar's exclusive zone (8 + 40 px)
POP_SIDE=37 # popover shadow margin, see eww.scss .pop

ensure_daemon() {
  e ping >/dev/null 2>&1 && return
  e daemon >/dev/null 2>&1
  for _ in $(seq 50); do e ping >/dev/null 2>&1 && return; sleep 0.05; done
}

# cover URL -> local files: a round "disc" for the pill, a rounded square
# for the popover. Cached by URL.
covers() {
  local url="$1" key src disc big
  if [ -z "$url" ]; then
    echo "$cache/none-disc.png $cache/none-big.png"
    [ -s "$cache/none-disc.png" ] && return
    src="$cache/none.png"
    magick -size 256x256 radial-gradient:'#5a5a66-#26262c' "$src"
  else
    key="$(printf '%s' "$url" | md5sum | cut -c1-16)"
    disc="$cache/$key-disc.png"
    big="$cache/$key-big.png"
    echo "$disc $big"
    [ -s "$disc" ] && [ -s "$big" ] && return
    src="$cache/$key-src"
    case "$url" in
      data:*) printf '%s' "${url#*,}" | base64 -d >"$src" 2>/dev/null ;;
      file://*)
        local path="${url#file://}"
        cp -f "$(printf '%b' "${path//%/\\x}")" "$src" 2>/dev/null
        ;;
      http*://*) curl -fsSL --max-time 5 "$url" -o "$src" 2>/dev/null ;;
    esac
    [ -s "$src" ] || { covers ""; return; }
  fi
  local name="${src%-src}"
  name="${name%.png}"
  # disc: round cover with a small spindle hole, like a record
  magick "${src}[0]" -resize 96x96^ -gravity center -extent 96x96 \
    \( -size 96x96 xc:none -fill white -draw "circle 48,48 48,1" -fill black -draw "circle 48,48 48,41" \) \
    -alpha set -compose DstIn -composite "$name-disc.png" 2>/dev/null
  magick "${src}[0]" -resize 480x480^ -gravity center -extent 480x480 \
    \( -size 480x480 xc:none -fill white -draw "roundrectangle 0,0 479,479 44,44" \) \
    -alpha set -compose DstIn -composite "$name-big.png" 2>/dev/null
  rm -f "$cache"/*-src
}

hms() { printf '%d:%02d' $(($1 / 60)) $(($1 % 60)); }

watch() {
  ensure_daemon
  local shown=0
  playerctl --follow metadata --format \
    $'{{status}}\t{{playerName}}\t{{title}}\t{{artist}}\t{{album}}\t{{mpris:artUrl}}\t{{mpris:length}}' 2>/dev/null |
    while IFS=$'\t' read -r status player title artist album art len; do
      if [ -z "$status" ] || [ "$status" = Stopped ] || [ -z "$title$artist" ]; then
        [ "$shown" = 1 ] && { e close media mediapop >/dev/null 2>&1; shown=0; }
        echo '{"text": ""}'
        continue
      fi
      read -r disc big < <(covers "$art")
      len=$(((${len:-0} + 0) / 1000000))
      line="$title"
      [ -n "$artist" ] && line="$title  ·  $artist"
      e update media="$(jq -cn --arg s "$status" --arg p "$player" --arg t "$title" --arg a "$artist" \
        --arg al "$album" --arg d "$disc" --arg b "$big" --arg l "$line" --argjson len "$len" --arg lt "$(hms "$len")" \
        '{status: $s, player: $p, title: $t, artist: $a, album: $al, disc: $d, cover: $b, line: $l, len: $len, lentxt: $lt}')"
      if [ "$shown" = 0 ]; then
        e open media --pos "${PILL_X}x${PILL_Y}" >/dev/null 2>&1
        shown=1
      fi
      # the slot the pill covers; its width is set in styles/forge.css
      printf '{"text": " ", "class": "%s"}\n' "$([ "$status" = Playing ] && echo playing || echo paused)"
    done
  e close media mediapop >/dev/null 2>&1
}

pos() {
  local p
  p=$(playerctl position 2>/dev/null | cut -d. -f1)
  p=${p:-0}
  printf '{"pos": %d, "txt": "%s"}\n' "$p" "$(hms "$p")"
}

# the open popover, for the spectrum (forge-visualizer; see forge-pop)
note_pop() { local f="${XDG_RUNTIME_DIR:-/tmp}/forge/pop"; mkdir -p "${f%/*}" && echo "$1" >"$f"; }

open_pop() {
  [ "$(e get pop 2>/dev/null)" = mediapop ] && return
  for w in sound network bluetooth calendar closer; do e close "$w" >/dev/null 2>&1; done
  e update pop=mediapop media_pos="$(pos)"
  note_pop mediapop
  e open mediapop --pos "$((PILL_X - POP_SIDE))x0" >/dev/null 2>&1
  hyprctl dispatch 'hl.dsp.submap("forgepop")' >/dev/null 2>&1
}

close_pop() {
  e update pop=""
  note_pop ""
  e close mediapop >/dev/null 2>&1
  hyprctl dispatch 'hl.dsp.submap("reset")' >/dev/null 2>&1
}

hover() {
  # hover pill|pop 1|0; open after a short rest on the pill, close a moment
  # after the pointer has left both, so crossing the gap does not flicker
  e update "hover_$1=$2"
  if [ "$2" = 1 ] && [ "$1" = pill ]; then
    sleep 0.35
    [ "$(e get hover_pill)" = 1 ] && open_pop
  elif [ "$2" = 0 ]; then
    sleep 0.4
    [ "$(e get hover_pill)" != 1 ] && [ "$(e get hover_pop)" != 1 ] &&
      [ "$(e get pop)" = mediapop ] && close_pop
  fi
}

case "${1:-}" in
  watch) watch ;;
  hover) hover "$2" "$3" ;;
  pop) if [ "$(e get pop 2>/dev/null)" = mediapop ]; then close_pop; else open_pop; fi ;;
  close) close_pop ;;
  pos) pos ;;
  seek) playerctl position "$(printf '%.0f' "$2")" ;;
  *) echo "usage: forge-media watch | pop | hover pill|pop 0|1 | pos | seek SECONDS" >&2; exit 2 ;;
esac
