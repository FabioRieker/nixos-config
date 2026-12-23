# Wallpaper picker in two steps: a category, then a grid of its wallpapers.
#
# Categories are the folders under ~/Pictures/Wallpapers, found every time the
# picker opens, so a new folder is a new category. Folders named *-animated
# are shown together as "Animated". The current theme's own wallpapers are
# one more category. The choice is applied through HyDE's wallpaper script,
# so colours, caches and the lock screen follow as usual.
#
# Thumbnails are kept in ~/.cache/hyde/forge-wall, keyed by path, size and
# modification time; only new or changed files are rendered.

root="${FORGE_WALLPAPERS:-$HOME/Pictures/Wallpapers}"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/hyde/forge-wall"
theme="${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes/forge-wallgrid.rasi"
exts='jpg|jpeg|png|webp|gif|bmp|mp4|webm|mkv|mov'
mkdir -p "$cache"

# --warm: render every missing thumbnail and exit (run in the background
# when the picker opens, so a category's grid is usually ready at once).
if [ "${1:-}" = --warm ]; then
  warm=1
elif pgrep -u "$USER" -x rofi >/dev/null; then
  pkill -u "$USER" -x rofi
  exit 0
fi

pretty() {
  # StarWars -> Star Wars, the-shire_lotr.jpg -> The shire lotr
  local s="${1%.*}"
  s="$(sed -E 's/([a-z])([A-Z])/\1 \2/g; s/[-_]+/ /g; s/ +/ /g' <<<"$s")"
  printf '%s' "${s^}"
}

theme_dir() {
  local name=""
  # shellcheck disable=SC1091
  [ -f "$HOME/.local/state/hyde/staterc" ] && name="$(. "$HOME/.local/state/hyde/staterc"; echo "${HYDE_THEME:-}")"
  [ -n "$name" ] && [ -d "$HOME/.config/hyde/themes/$name/wallpapers" ] && echo "$HOME/.config/hyde/themes/$name/wallpapers"
}

# files_of CATEGORY: one wallpaper path per line, sorted.
files_of() {
  local dirs=()
  case "$1" in
    Animated) for d in "$root"/*-animated; do [ -d "$d" ] && dirs+=("$d"); done ;;
    Theme) dirs=("$(theme_dir)") ;;
    *) dirs=("$root/$1") ;;
  esac
  [ ${#dirs[@]} -gt 0 ] && [ -n "${dirs[0]}" ] || return 0
  find -L "${dirs[@]}" -maxdepth 1 -type f -regextype posix-extended \
    -iregex ".*\.($exts)$" 2>/dev/null | sort
}

thumb_of() {
  local key
  key="$(stat -Lc '%n|%s|%Y' "$1" | md5sum)"
  printf '%s/%s.png' "$cache" "${key%% *}"
}

render() {
  # render SOURCE THUMB: a rounded square, the first frame for videos.
  local src="$1" out="$2" frame=""
  case "${src,,}" in
    *.mp4 | *.webm | *.mkv | *.mov)
      frame="$(mktemp --suffix=.png)"
      ffmpegthumbnailer -s 640 -t 15 -i "$src" -o "$frame" >/dev/null 2>&1 || return 0
      src="$frame"
      ;;
  esac
  local tmp="$out.$$.$RANDOM.png"
  magick "${src}[0]" -thumbnail 512x512^ -gravity center -extent 512x512 \
    \( -size 512x512 xc:none -fill white -draw "roundrectangle 0,0 511,511 40,40" \) \
    -alpha set -compose DstIn -composite "$tmp" 2>/dev/null &&
    mv -f "$tmp" "$out"
  rm -f "$tmp"
  [ -n "$frame" ] && rm -f "$frame"
  return 0
}
export -f render

ensure_thumbs() {
  local quiet=0
  [ "${1:-}" = -q ] && quiet=1 && shift
  local f t todo=()
  for f in "$@"; do
    t="$(thumb_of "$f")"
    [ -s "$t" ] || todo+=("$f" "$t")
  done
  [ ${#todo[@]} -eq 0 ] && return 0
  [ "$quiet" = 1 ] || notify-send -a "Wallpapers" -t 1500 "Preparing previews" "$((${#todo[@]} / 2)) new" 2>/dev/null
  printf '%s\0' "${todo[@]}" | xargs -0 -n 2 -P "$(nproc)" bash -c 'render "$1" "$2"' _
}

categories() {
  local d n
  for d in "$root"/*/; do
    n="$(basename "$d")"
    case "$n" in *-animated) continue ;; esac
    echo "$n"
  done
  compgen -G "$root/*-animated" >/dev/null && echo Animated
  [ -n "$(theme_dir)" ] && echo Theme
}

rofi_grid() {
  # rofi_grid PROMPT COLUMNS ROWS ICON_EM [EXTRA_THEME]
  rofi -dmenu -i -format i -theme "$theme" -p "$1" \
    -theme-str "listview { columns: $2; lines: $3; } element-icon { size: $4em; } ${5:-}"
}

if [ "${warm:-0}" = 1 ]; then
  mapfile -t all < <(for c in $(categories); do files_of "$c"; done)
  ensure_thumbs -q "${all[@]}"
  exit 0
fi

# Step 1: categories, each with the thumbnail of its first wallpaper.
mapfile -t cats < <(categories)
[ ${#cats[@]} -gt 0 ] || { notify-send -a "Wallpapers" "No wallpapers in $root"; exit 1; }
reps=()
labels=()
for c in "${cats[@]}"; do
  mapfile -t fs < <(files_of "$c")
  [ ${#fs[@]} -gt 0 ] || continue
  reps+=("${fs[0]}")
  labels+=("$c|${#fs[@]}")
done
ensure_thumbs "${reps[@]}"
nice -n 15 "$0" --warm >/dev/null 2>&1 &

# The last tile opens the wallpaper settings (slideshow, transitions,
# colours): forge-wallsettings.
cols=$((${#labels[@]} + 1))
[ "$cols" -gt 6 ] && cols=6
rows=$(((${#labels[@]} + 1 + cols - 1) / cols))
settings_icon="$cache/settings.png"
[ -s "$settings_icon" ] || magick -size 512x320 xc:'#2a2a33' -gravity center -fill '#d6d6de' \
  -font DejaVu-Sans -pointsize 150 -annotate +0+0 '⚙' "$settings_icon" 2>/dev/null
pick=$(
  {
  for i in "${!labels[@]}"; do
    c="${labels[i]%|*}"
    printf '%s  ·  %s\0icon\x1f%s\n' "$(pretty "$c")" "${labels[i]#*|}" "$(thumb_of "${reps[i]}")"
  done
  printf 'Settings\0icon\x1f%s\n' "$settings_icon"
  } | rofi_grid "Wallpapers" "$cols" "$rows" 13
) || exit 0
[ "$pick" = "${#labels[@]}" ] && exec forge-wallsettings
category="${labels[pick]%|*}"

# Step 2: the grid of that category. Names stay searchable but are not
# drawn: most are download ids, the picture says more.
mapfile -t files < <(files_of "$category")
ensure_thumbs "${files[@]}"
pick=$(
  for f in "${files[@]}"; do
    printf '%s\0icon\x1f%s\n' "$(pretty "$(basename "$f")")" "$(thumb_of "$f")"
  done | rofi_grid "$(pretty "$category")" 6 3 13 "element-text { enabled: false; }"
) || exit 0

exec hyde-shell wallpaper.sh -G -s "${files[pick]}"
