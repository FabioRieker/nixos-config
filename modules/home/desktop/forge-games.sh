# forge-games: the game library (SUPER+G). Installed Steam, Heroic and
# Lutris games in a cover grid, in the wallpaper picker's style; picking one
# starts it through its launcher. Covers are cached in ~/.cache/forge/games.

cache="${XDG_CACHE_HOME:-$HOME/.cache}/forge/games"
theme="${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes/forge-wallgrid.rasi"
steam="$HOME/.local/share/Steam"
heroic="${XDG_CONFIG_HOME:-$HOME/.config}/heroic"
mkdir -p "$cache"
pgrep -u "$USER" -x rofi >/dev/null && { pkill -u "$USER" -x rofi; exit 0; }

# cover PATH KEY: a 300x450 card, or a placeholder with the initial
cover() {
  local out="$cache/$2.png"
  if [ ! -s "$out" ]; then
    if [ -n "$1" ] && [ -s "$1" ]; then
      magick "$1[0]" -resize 300x450^ -gravity center -extent 300x450 "$out" 2>/dev/null
    else
      magick -size 300x450 gradient:'#3a3a44-#1c1c22' -gravity center -fill '#d0d0d8' \
        -pointsize 120 -annotate +0+0 "${3:0:1}" "$out" 2>/dev/null
    fi
  fi
  echo "$out"
}

list() {
  # Steam: every library folder's app manifests, minus Proton and runtimes
  if [ -f "$steam/steamapps/libraryfolders.vdf" ]; then
    grep -oP '"path"\s+"\K[^"]+' "$steam/steamapps/libraryfolders.vdf" | while read -r lib; do
      for m in "$lib"/steamapps/appmanifest_*.acf; do
        [ -f "$m" ] || continue
        id=$(grep -oP '"appid"\s+"\K[0-9]+' "$m")
        name=$(grep -oP '"name"\s+"\K[^"]+' "$m")
        [[ "$name" =~ ^(Proton|Steam\ Linux\ Runtime|Steamworks\ Common) ]] && continue
        art=$(find "$steam/appcache/librarycache/$id" "$steam/appcache/librarycache" -maxdepth 1 \
          \( -name 'library_600x900*.jpg' -o -name "${id}_library_600x900.jpg" \) 2>/dev/null | head -1)
        printf '%s\t%s\t%s\n' "$name" "steam://rungameid/$id" "$(cover "$art" "steam-$id" "$name")"
      done
    done
  fi
  # Heroic: Epic (legendary) and GOG installs
  for f in "$heroic/legendaryConfig/legendary/installed.json" "$heroic/gog_store/installed.json"; do
    [ -f "$f" ] || continue
    runner=legendary
    [[ "$f" == *gog_store* ]] && runner=gog
    jq -r 'if type == "object" and has("installed") then .installed[] else (if type == "object" then .[] else .[] end) end
      | [(.title // .app_name // .appName), (.app_name // .appName)] | @tsv' "$f" 2>/dev/null |
      while IFS=$'\t' read -r name app; do
        [ -n "$app" ] || continue
        # the store cache keeps a cover URL for each title; fetch it once
        url=$(jq -r --arg a "$app" '[.. | objects | select((.app_name // .appName) == $a) | (.art_square // .art_cover // empty)][0] // empty' \
          "$heroic"/store_cache/*library*.json 2>/dev/null | head -1)
        img="$cache/heroic-$app.src"
        [ -s "$img" ] || { [ -n "$url" ] && curl -fsSL --max-time 8 "$url" -o "$img" 2>/dev/null; }
        printf '%s\t%s\t%s\n' "${name:-$app}" "heroic://launch?appName=$app&runner=$runner" "$(cover "$img" "heroic-$app" "${name:-$app}")"
      done
  done
  # Lutris
  if command -v lutris >/dev/null; then
    lutris -lo -j 2>/dev/null | jq -r '.[] | [.name, .id, .slug] | @tsv' 2>/dev/null |
      while IFS=$'\t' read -r name id slug; do
        img="$HOME/.local/share/lutris/coverart/$slug.jpg"
        printf '%s\t%s\t%s\n' "$name" "lutris:rungameid/$id" "$(cover "$img" "lutris-$slug" "$name")"
      done
  fi
}

mapfile -t games < <(list | sort -f)
if [ "${#games[@]}" = 0 ]; then
  rofi -theme "${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes/forge-list.rasi" -markup -e \
    "<b>No games yet</b>
Games installed in Steam, Heroic or Lutris show up here with their covers."
  exit 0
fi

pick=$(for g in "${games[@]}"; do
  IFS=$'\t' read -r name _ img <<<"$g"
  printf '%s\0icon\x1f%s\n' "$name" "$img"
done | rofi -dmenu -i -format i -p Games -show-icons -theme "$theme" \
  -theme-str 'element-icon { size: 12em; } element-text { enabled: true; }') || exit 0

IFS=$'\t' read -r _ uri _ <<<"${games[pick]}"
setsid -f xdg-open "$uri" >/dev/null 2>&1
