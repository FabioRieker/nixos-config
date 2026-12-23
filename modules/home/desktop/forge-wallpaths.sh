# forge-wallpaths: keep HyDE's wallpaper folders ([wallpaper] custom_paths in
# ~/.config/hyde/config.toml) in step with the folders under
# ~/Pictures/Wallpapers, so a new collection works everywhere (next and
# previous, the slideshow, the picker) without editing anything.
# Folders already listed keep their order; new ones are added sorted.
# Animated sets (*-animated) are left out (the image backend cannot use them),
# and so is Favorites: it only links to pictures that are already listed.

root="$HOME/Pictures/Wallpapers"
conf="${XDG_CONFIG_HOME:-$HOME/.config}/hyde/config.toml"
[ -d "$root" ] && [ -f "$conf" ] || exit 0

mapfile -t have < <(find -L "$root" -mindepth 1 -maxdepth 1 -type d ! -name '*-animated' ! -name 'Favorites' ! -name '.*' | sort)
[ "${#have[@]}" -gt 0 ] || exit 0

# the folders listed now, in their order
mapfile -t listed < <(awk '/^\[wallpaper\]/{w=1;next} /^\[/{w=0} w && /custom_paths/{c=1} c{print} c && /\]/{exit}' "$conf" |
  grep -o '"[^"]*"' | tr -d '"')

want=()
for d in "${listed[@]}"; do [ -d "$d" ] && want+=("$d"); done
for d in "${have[@]}"; do
  printf '%s\n' "${want[@]}" | grep -qxF "$d" || want+=("$d")
done
[ "$(printf '%s\n' "${want[@]}")" = "$(printf '%s\n' "${listed[@]}")" ] && exit 0

block="custom_paths = ["
for d in "${want[@]}"; do block+=$'\n'"  \"$d\","; done
block+=$'\n'"]"
tmp="$conf.tmp.$$"
awk -v block="$block" '
  /^\[wallpaper\]/ { print; w = 1; if (!done) { print block; done = 1 }; next }
  /^\[/ { w = 0 }
  w && /custom_paths/ { skip = 1 }
  skip { if (/\]/) skip = 0; next }
  { print }
  END { if (!done) { print "\n[wallpaper]"; print block } }
' "$conf" >"$tmp" && mv -f "$tmp" "$conf"
