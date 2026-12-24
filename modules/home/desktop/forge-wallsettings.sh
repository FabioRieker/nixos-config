# forge-wallsettings: every wallpaper setting in one menu ("Settings" in the
# wallpaper picker, SUPER+SHIFT+W). Saved in ~/.config/forge/wallpaper.toml
# (yours, not the repo's); wallpaper.env next to it carries the transition to
# HyDE's wallpaper script.
#
#   forge-wallsettings          the settings screen of forge-wallpicker
#   forge-wallsettings get KEY  one value (used by forge-slideshow)

dir="${XDG_CONFIG_HOME:-$HOME/.config}/forge"
file="$dir/wallpaper.toml"
walls="$HOME/Pictures/Wallpapers"
theme="${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes/forge-launcher.rasi"
mkdir -p "$dir"

defaults() {
  cat <<'TOML'
# Wallpaper settings, written by forge-wallsettings (SUPER+SHIFT+W, Settings).
slideshow = false
interval = 30          # minutes
categories = "all"     # "all", "current" or names separated by commas
order = "random"       # random or sequential
transition = "auto"    # auto (fade from the picker, wipe for next/previous), grow, wipe, fade, random
duration = 0.7         # seconds
animated = false       # animated wallpapers in the slideshow
TOML
}
[ -s "$file" ] || defaults >"$file"

get() { awk -F' *= *' -v k="$1" '$1 == k { sub(/ *#.*/, "", $2); gsub(/"/, "", $2); print $2; exit }' "$file"; }
put() {
  local v="$2"
  [[ "$v" =~ ^(true|false|[0-9.]+)$ ]] || v="\"$v\""
  if grep -q "^$1 *=" "$file"; then
    sed -i "s|^$1 *=[^#]*|$1 = $v |" "$file"
  else
    echo "$1 = $v" >>"$file"
  fi
  env_file
}

env_file() {
  local t
  t=$(get transition)
  {
    echo "wallTransDuration=$(get duration)"
    [ "$t" != auto ] && echo "FORGE_WALL_TRANSITION=$t"
  } >"$dir/wallpaper.env"
}

menu() { rofi -dmenu -i -p "$1" -theme "$theme" -theme-str 'window { width: 34em; } listview { lines: 9; } inputbar { children: [ "entry" ]; } element-icon { enabled: false; }' ${2:+-mesg "$2"}; }

colours() {
  case "$(grep -oP 'enableWallDcol="\K[0-9]' "${XDG_STATE_HOME:-$HOME/.local/state}/hyde/staterc" 2>/dev/null)" in
    0) echo "Theme colours" ;; 1) echo "From the wallpaper" ;; 2) echo "From the wallpaper, dark" ;; 3) echo "From the wallpaper, light" ;; *) echo "?" ;;
  esac
}

set_colours() {
  # HyDE's wallbash modes: 0 theme, 1 auto, 2 dark, 3 light
  local m="$1" st="${XDG_STATE_HOME:-$HOME/.local/state}/hyde/staterc"
  sed -i "s/^enableWallDcol=.*/enableWallDcol=\"$m\"/" "$st"
  hyde-shell theme.switch.sh >/dev/null 2>&1 &
}

pick_categories() {
  local sel cur
  while :; do
    cur=$(get categories)
    sel=$({
      echo "Done"
      echo "$([ "$cur" = all ] && echo "[x]" || echo "[ ]") All categories"
      echo "$([ "$cur" = current ] && echo "[x]" || echo "[ ]") Only the current category"
      for d in "$walls"/*/; do
        n=$(basename "$d")
        [[ ",$cur," == *",$n,"* ]] && echo "[x] $n" || echo "[ ] $n"
      done
    } | menu "Categories" "Which wallpapers the slideshow uses") || return
    case "$sel" in
      Done) return ;;
      *"All categories") put categories all ;;
      *"Only the current category") put categories current ;;
      *)
        n="${sel#\[?\] }"
        if [[ ",$cur," == *",$n,"* ]]; then
          cur=$(tr ',' '\n' <<<"$cur" | grep -vx "$n" | paste -sd,)
        else
          [[ "$cur" == all || "$cur" == current ]] && cur=""
          cur="${cur:+$cur,}$n"
        fi
        put categories "${cur:-all}"
        ;;
    esac
  done
}

if [ "${1:-}" = get ]; then get "$2"; exit; fi
# the settings screen lives in the wallpaper picker; this menu is the fallback
command -v forge-wallpicker >/dev/null && exec forge-wallpicker --settings

while :; do
  ss=$(get slideshow)
  sel=$(printf '%s\n' \
    "Slideshow: $([ "$ss" = true ] && echo on || echo off)" \
    "Change every: $(get interval) min" \
    "Categories: $(get categories)" \
    "Order: $(get order)" \
    "Transition: $(get transition)" \
    "Transition length: $(get duration) s" \
    "Colours: $(colours)" \
    "Animated wallpapers: $([ "$(get animated)" = true ] && echo on || echo off)" \
    "Close" | menu "Wallpaper settings") || exit 0
  case "$sel" in
    Slideshow:*) put slideshow "$([ "$ss" = true ] && echo false || echo true)"; systemctl --user start forge-slideshow.service 2>/dev/null ;;
    "Change every"*) v=$(printf '%s\n' 5 15 30 60 1440 | menu "Minutes (1440 = a day)") && put interval "$v" ;;
    Categories:*) pick_categories ;;
    Order:*) put order "$([ "$(get order)" = random ] && echo sequential || echo random)" ;;
    Transition:*) v=$(printf '%s\n' auto grow wipe fade random | menu "Transition") && put transition "$v" ;;
    "Transition length"*) v=$(printf '%s\n' 0.5 0.7 0.9 1.2 | menu "Seconds") && put duration "$v" ;;
    Colours:*)
      v=$(printf '%s\n' "From the wallpaper" "From the wallpaper, dark" "From the wallpaper, light" "Theme colours" | menu "Colours") || continue
      case "$v" in "Theme colours") set_colours 0 ;; "From the wallpaper") set_colours 1 ;; *dark) set_colours 2 ;; *light) set_colours 3 ;; esac
      ;;
    "Animated wallpapers"*) put animated "$([ "$(get animated)" = true ] && echo false || echo true)" ;;
    *) exit 0 ;;
  esac
done
