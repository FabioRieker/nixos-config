#!/usr/bin/env bash
# Wallpapers cut to the screen size, so awww never resizes a large picture
# while it draws a transition (the library has 4K to 8K images).
#
#   forge-wallscale get FILE   print the screen-sized copy of FILE, or FILE
#                              itself if there is none yet (one is made in
#                              the background for next time)
#   forge-wallscale all        make the missing copies for the whole library
set -u

root="$HOME/Pictures/Wallpapers"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/forge/wallscaled"
mkdir -p "$cache"

# The largest monitor, in physical pixels.
size() {
  local s
  # (Hyprland's placeholder output while the screen is off does not count:
  # a copy made for it would be shown enlarged once the screen is back)
  s=$(hyprctl -j monitors 2>/dev/null | jq -r 'map(select(.name != "FALLBACK")) | max_by(.width * .height) | "\(.width)x\(.height)"' 2>/dev/null)
  [[ "$s" =~ ^[0-9]+x[0-9]+$ ]] || s=3440x1440
  echo "$s"
}

target() {
  local key
  # keyed by the real file, so a link to it (Favorites) shares its copy
  key=$(stat -Lc '%n|%s|%Y' "$(readlink -f "$1")" | md5sum | cut -c1-16)
  echo "$cache/$key-$2-q97.jpg"
}

scalable() {
  case "${1,,}" in
    *.jpg | *.jpeg | *.png | *.webp) return 0 ;;
    *) return 1 ;;
  esac
}

make() {
  local src="$1" out="$2" sz="$3"
  # Near-lossless JPEG at screen size (Lanczos, quality 97, full colour
  # resolution): keeps fine grain, about 2 MB, still quick to decode.
  nice -n 19 magick "${src}[0]" -auto-orient -filter Lanczos -resize "${sz}^" -gravity center \
    -extent "$sz" -strip -quality 97 -sampling-factor 4:4:4 "$out.tmp.jpg" &&
    mv -f "$out.tmp.jpg" "$out"
}

case "${1:-}" in
  get)
    f="${2:?file}"
    sz=$(size)
    if ! scalable "$f"; then
      echo "$f"
      exit 0
    fi
    out=$(target "$f" "$sz")
    if [ -s "$out" ]; then
      echo "$out"
    else
      echo "$f"
      (make "$f" "$out" "$sz" >/dev/null 2>&1 &)
    fi
    ;;
  all)
    sz=$(size)
    keep=$(mktemp)
    while IFS= read -r -d '' f; do
      scalable "$f" || continue
      out=$(target "$f" "$sz")
      echo "$out" >>"$keep"
      [ -s "$out" ] || make "$f" "$out" "$sz"
    done < <(find -L "$root" -type f -not -path '*-animated/*' -print0)
    # Copies of pictures that are gone or changed.
    find "$cache" -type f | grep -vxFf "$keep" | xargs -r rm -f
    rm -f "$keep"
    ;;
  *)
    echo "usage: forge-wallscale get FILE | all" >&2
    exit 2
    ;;
esac
