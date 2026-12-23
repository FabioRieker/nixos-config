# forge-spotlight: one search box (SUPER+Space) for apps, files, sums and
# unit or currency conversions, the web and commands. It is a rofi script
# mode, drawn in the forge launcher style.
#
# Typing filters apps and files as you go. Enter on text that matches
# nothing (or Ctrl+Enter on any text) evaluates it: if qalc understands it (2+2, 20 cm to in, 50 EUR to
# USD) the answer is shown and can be copied; otherwise you can search the
# web for it or run it as a command.

cache="${XDG_CACHE_HOME:-$HOME/.cache}/forge"
files="$cache/spotlight-files"
mkdir -p "$cache"

if [ -z "${ROFI_RETV:-}" ]; then
  # Started by hand or from the key: index files in the background (fresh
  # for 10 minutes), then open rofi on this script.
  if [ ! -s "$files" ] || [ -n "$(find "$files" -mmin +10 2>/dev/null)" ]; then
    (fd --type f --hidden --follow --max-depth 6 --max-results 20000 \
      --exclude .git --exclude .cache --exclude node_modules --exclude .local/share/Steam \
      --exclude .local/share/Trash --exclude .mozilla --exclude .zen --exclude .var \
      --exclude .npm --exclude .cargo --exclude .rustup --exclude .gradle --exclude .m2 \
      --exclude '.config/*/Cache*' --exclude .local/state --exclude go \
      . "$HOME" 2>/dev/null | sed "s|^$HOME/||" >"$files.tmp" && mv "$files.tmp" "$files") &
  fi
  exec rofi -show spotlight -modi "spotlight:$0" -show-icons -i \
    -theme "${XDG_CONFIG_HOME:-$HOME/.config}/rofi/themes/forge-launcher.rasi" \
    -theme-str 'window { width: 46em; } listview { lines: 9; } inputbar { children: [ "entry" ]; }'
fi

row() { printf '%s\0icon\x1f%s\x1finfo\x1f%s\n' "$1" "$2" "$3"; }

apps() {
  # name, icon and desktop id of every visible application
  local d f
  for d in ${XDG_DATA_DIRS//:/ } "$HOME/.local/share"; do
    [ -d "$d/applications" ] && find -L "$d/applications" -maxdepth 1 -name '*.desktop' 2>/dev/null
  done | awk -F/ '!seen[$NF]++' | while read -r f; do
    awk -v id="$(basename "$f" .desktop)" -F= '
      /^\[/ { main = ($0 == "[Desktop Entry]") }
      main && /^Name=/ && !n { n = substr($0, 6) }
      main && /^Icon=/ && !i { i = substr($0, 6) }
      main && /^(NoDisplay|Hidden)=true/ { skip = 1 }
      main && /^Type=/ && $2 != "Application" { skip = 1 }
      END { if (n != "" && !skip) printf "%s\0icon\x1f%s\x1finfo\x1fapp:%s\n", n, i, id }' "$f"
  done | sort -u -t $'\0' -k1,1
}

home_files() {
  [ -s "$files" ] || return
  awk -v h="$HOME" '{ printf "%s\0icon\x1ftext-x-generic\x1finfo\x1ffile:%s/%s\x1fmeta\x1f%s\n", $0, h, $0, $0 }' "$files"
}

printf '\0prompt\x1fSearch\n'
printf '\0markup-rows\x1ffalse\n'
printf '\0no-custom\x1ffalse\n'

case "${ROFI_RETV}" in
  0)
    apps
    home_files
    ;;
  1)
    # an existing row
    case "${ROFI_INFO:-}" in
      app:*) setsid -f gtk-launch "${ROFI_INFO#app:}" >/dev/null 2>&1 ;;
      file:*) setsid -f xdg-open "${ROFI_INFO#file:}" >/dev/null 2>&1 ;;
      copy:*) printf '%s' "${ROFI_INFO#copy:}" | wl-copy ;;
      web:*) setsid -f xdg-open "https://duckduckgo.com/?q=$(jq -rn --arg q "${ROFI_INFO#web:}" '$q|@uri')" >/dev/null 2>&1 ;;
      run:*) setsid -f sh -c "${ROFI_INFO#run:}" >/dev/null 2>&1 ;;
    esac
    exit 0
    ;;
  2)
    # typed text that matched nothing
    q="$1"
    ans=$(timeout 2 qalc -t -s 'update exchange rates 1' "$q" 2>/dev/null | tail -1)
    if [ -n "$ans" ] && [ "$ans" != "$q" ] && ! grep -qiE 'error|warning' <<<"$ans"; then
      printf '\0message\x1f= %s\n' "$ans"
      row "Copy  $ans" edit-copy "copy:$ans"
    fi
    row "Search the web for “$q”" web-browser "web:$q"
    row "Run  $q" utilities-terminal "run:$q"
    ;;
esac
