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
  s=$(hyprctl -j monitors 2>/dev/null | jq -r 'max_by(.width * .height) | "\(.width)x\(.height)"' 2>/dev/null)
  [[ "$s" =~ ^[0-9]+x[0-9]+$ ]] || s=3440x1440
  echo "$s"
}

target() {
  local key
  key=$(stat -Lc '%n|%s|%Y' "$1" | md5sum | cut -c1-16)
  echo "$cache/$key-$2.png"
}

scalable() {
  case "${1,,}" in
    *.jpg | *.jpeg | *.png | *.webp) return 0 ;;
    *) return 1 ;;
  esac
}

make() {
  local src="$1" out="$2" sz="$3"
  # Lossless PNG at screen size: quick for awww to decode, no new artefacts.
  nice -n 19 magick "${src}[0]" -auto-orient -resize "${sz}^" -gravity center \
    -extent "$sz" -strip -define png:compression-level=1 "$out.tmp.png" &&
    mv -f "$out.tmp.png" "$out"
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
    find "$cache" -type f -name '*.png' | grep -vxFf "$keep" | xargs -r rm -f
    rm -f "$keep"
    ;;
  *)
    echo "usage: forge-wallscale get FILE | all" >&2
    exit 2
    ;;
esac
