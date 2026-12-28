# forge-slideshow: changes the wallpaper on the schedule set in
# forge-wallsettings. Run every few minutes by a user timer; it does nothing
# while the slideshow is off, the interval has not passed, the screen is
# locked, game mode is on or a window is fullscreen.

walls="$HOME/Pictures/Wallpapers"
stamp="${XDG_STATE_HOME:-$HOME/.local/state}/forge/slideshow-last"
mkdir -p "$(dirname "$stamp")"
get() { forge-wallsettings get "$1"; }

[ "$(get slideshow)" = true ] || exit 0
now=$(date +%s)
last=$(cat "$stamp" 2>/dev/null || echo 0)
[ $((now - last)) -ge $(($(get interval) * 60 - 30)) ] || exit 0
pgrep -x hyprlock >/dev/null && exit 0
pgrep -u "$(id -u)" -f forge-lock-run >/dev/null && exit 0
[ "$(forge-gamemode status)" = on ] && exit 0
[ "$(hyprctl -j activewindow 2>/dev/null | jq -r '.fullscreen // 0')" != 0 ] && exit 0

cats=$(get categories)
current=$(readlink -f "${XDG_CACHE_HOME:-$HOME/.cache}/hyde/wall.set" 2>/dev/null)
case "$cats" in
  all) dirs=("$walls") ;;
  current) dirs=("$(dirname "$current")") ;;
  *) IFS=, read -ra names <<<"$cats"; dirs=(); for n in "${names[@]}"; do dirs+=("$walls/$n"); done ;;
esac
anim=$(get animated)
pat=(-iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp')
[ "$anim" = true ] && pat+=(-o -iname '*.gif' -o -iname '*.mp4' -o -iname '*.webm')
mapfile -t pool < <(find -L "${dirs[@]}" -type f \( "${pat[@]}" \) 2>/dev/null |
  if [ "$anim" = true ]; then cat; else grep -v -- '-animated/'; fi |
  # favourites are links to wallpapers already in the pool
  if [ "$cats" = Favorites ]; then cat; else grep -v -- '/Favorites/'; fi | sort)
[ "${#pool[@]}" -gt 0 ] || exit 0

if [ "$(get order)" = sequential ]; then
  next="${pool[0]}"
  for i in "${!pool[@]}"; do
    if [ "${pool[i]}" = "$current" ]; then next="${pool[(i + 1) % ${#pool[@]}]}"; break; fi
  done
else
  next="${pool[RANDOM % ${#pool[@]}]}"
fi
echo "$now" >"$stamp"
hyde-shell wallpaper.sh -G -s "$next" >/dev/null 2>&1
