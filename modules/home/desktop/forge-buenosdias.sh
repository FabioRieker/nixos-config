#!/usr/bin/env bash
# forge-buenosdias: on the first login of each day, a small card for a few
# seconds: a greeting for the time of day, the date, the weather, the server
# alerts of the last day, and a word about the disk and pending updates.
#
#   forge-buenosdias on|off|status   show it on the first login of the day (on
#                                    by default)
#   forge-buenosdias start           with the session: show it if it is on and
#                                    today has not had one yet
#   forge-buenosdias show            show it now (a floating terminal; any key
#                                    or 8 seconds closes it)
#   forge-buenosdias card            print the card here (what the window runs)
#   forge-buenosdias preview OUT.png draw it to an image, without any window
#
# ~/.config/forge/buenosdias.env (optional, private): NAME=... for the
# greeting (else the account name), CITY=... for the weather (else wttr.in
# goes by the connection's location). The weather is kept for an hour and
# left out quietly when offline. Server alerts come from forge-alerts, which
# writes each one down in ~/.cache/forge/alerts.log.
set -u

conf="${XDG_CONFIG_HOME:-$HOME/.config}/forge/buenosdias.env"
state="${XDG_STATE_HOME:-$HOME/.local/state}/forge/buenosdias"
cache="${XDG_CACHE_HOME:-$HOME/.cache}/forge"
mkdir -p "$(dirname "$state")" "$cache"

NAME="" CITY=""
# shellcheck disable=SC1090
[ -r "$conf" ] && . "$conf"
[ -n "$NAME" ] || NAME=$(id -un | sed 's/./\U&/')

is_on() { [ "$(sed -n 1p "$state" 2>/dev/null)" != off ]; }

greeting() {
  local h
  h=$((10#$(date +%H)))
  if [ "$h" -ge 6 ] && [ "$h" -lt 13 ]; then
    echo "Buenos días"
  elif [ "$h" -ge 13 ] && [ "$h" -lt 21 ]; then
    echo "Buenas tardes"
  else
    echo "Buenas noches"
  fi
}

weather() {
  local f="$cache/weather.txt" w
  if [ -s "$f" ] && [ $(($(date +%s) - $(stat -c %Y "$f"))) -lt 3600 ]; then
    cat "$f"
    return
  fi
  w=$(curl -fsS --max-time 3 "https://wttr.in/${CITY// /+}?format=%t+·+%C&lang=es&m" 2>/dev/null | head -1)
  # wttr.in answers errors in plain text too: keep only a temperature line
  case "$w" in *°C*) echo "$w" | tee "$f" ;; *) [ -s "$f" ] && cat "$f" ;; esac
}

# "N en 24 h · último: TITLE (hace X)"
alerts() {
  local f="$cache/alerts.log" now n last t ago
  [ -s "$f" ] || return 0
  now=$(date +%s)
  n=$(awk -F'\t' -v s=$((now - 86400)) '$1 >= s' "$f" | wc -l)
  [ "$n" -gt 0 ] || { echo "ninguno en 24 h"; return; }
  last=$(tail -1 "$f")
  t=${last%%$'\t'*}
  last=${last#*$'\t'}
  last=${last%%$'\t'*}
  ago=$(((now - t) / 60))
  if [ "$ago" -lt 60 ]; then ago="hace $ago min"; else ago="hace $((ago / 60)) h"; fi
  printf '%s en 24 h · último: %.40s (%s)\n' "$n" "$last" "$ago"
}

disk_free() { df --output=pcent / | tail -1 | tr -dc 0-9 | awk '{ print 100 - $1 }'; }

updates() { forge-updates show 2>/dev/null | jq -r '.count // 0' 2>/dev/null || echo 0; }

row() { printf '   %s  @D%-8s@0  %s\n' "$1" "$2" "$3"; }

# The card as lines with colour marks: @A accent, @B second accent, @D dim,
# @G good, @W warning, @0 back to normal (every mark is closed by @0).
lines() {
  local w a free u
  printf '\n'
  printf '   @A█▀▀ █   █▀ █▀▀ ▀█▀ █▀█@0\n'
  printf '   @B██▄ █▄▄ ▄█ ██▄  █  █▄█@0\n'
  printf '\n'
  printf '   @N%s, %s@0\n' "$(greeting)" "$NAME"
  printf '   @D%s · %s@0\n' "$(LC_TIME=es_ES.UTF-8 date '+%A, %-d de %B de %Y')" "$(date +%H:%M)"
  printf '\n'
  w=$(weather)
  [ -n "$w" ] && row '@A≈@0' tiempo "$w"
  a=$(alerts)
  [ -n "$a" ] && row '@A!@0' avisos "$a"
  free=$(disk_free)
  if [ -n "$free" ] && [ "$free" -lt 10 ]; then
    row '@W▾@0' disco "@Wsolo $free % libre en /@0"
  fi
  u=$(updates)
  if [ "${u:-0}" -gt 0 ]; then
    row '@A↑@0' sistema "$u actualizaciones pendientes"
  else
    row '@G✓@0' sistema "al día"
  fi
  printf '\n'
}

ansi() {
  sed -e 's/@A/\x1b[1;33m/g' -e 's/@B/\x1b[1;35m/g' -e 's/@D/\x1b[2m/g' -e 's/@G/\x1b[32m/g' \
    -e 's/@W/\x1b[1;31m/g' -e 's/@N/\x1b[1m/g' -e 's/@0/\x1b[0m/g'
}

card() {
  printf '\e[?25l'
  lines | ansi
  printf '   \e[2muna tecla para cerrar\e[0m'
  read -rsn1 -t 8 _ || true
}

# The terminal's colours (the wallpaper palette, kitty/theme.conf).
kcol() { # NAME FALLBACK
  sed -n "s/^$1[[:space:]]*\\(#[0-9A-Fa-f]\\{6\\}\\).*/\\1/p" "${XDG_CONFIG_HOME:-$HOME/.config}/kitty/theme.conf" 2>/dev/null | head -1 | grep . || echo "$2"
}

preview() {
  local out=${1:?preview OUT.png} bg fg a b d g w
  bg=$(kcol background '#141312') fg=$(kcol foreground '#ffffff')
  a=$(kcol color3 '#e2b665') b=$(kcol color5 '#c88d6a') d=$(kcol color8 '#716b65')
  g=$(kcol color2 '#6adc6a') w=$(kcol color1 '#dc7d6a')
  {
    printf '<span font="CaskaydiaCove Nerd Font Mono 15" foreground="%s">' "$fg"
    lines | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' |
      sed -e "s/@A/<span foreground=\"$a\" weight=\"bold\">/g" -e "s/@B/<span foreground=\"$b\" weight=\"bold\">/g" \
        -e "s/@D/<span foreground=\"$d\">/g" -e "s/@G/<span foreground=\"$g\">/g" \
        -e "s/@W/<span foreground=\"$w\" weight=\"bold\">/g" -e 's/@N/<span weight="bold">/g' -e 's#@0#</span>#g'
    printf '   <span foreground="%s">una tecla para cerrar</span>\n</span>' "$d"
  } >"$cache/buenosdias.pango"
  magick -background "$bg" "pango:@$cache/buenosdias.pango" -bordercolor "$bg" -border 24x18 "$out"
}

show() {
  # the terminal's own look and colours (the wallpaper palette)
  kitty --class forge-buenosdias --title "Buenos días" -o font_size=13 \
    -o initial_window_width=64c -o initial_window_height=15c -o remember_window_size=no \
    -o window_padding_width=14 -o confirm_os_window_close=0 \
    "$0" card >/dev/null 2>&1 &
}

case "${1:-}" in
  on | off) echo "$1" >"$state" && echo "$1" ;;
  status) is_on && echo on || echo off ;;
  start)
    is_on || exit 0
    today=$(date +%F)
    [ "$(sed -n 2p "$state" 2>/dev/null)" = "$today" ] && exit 0
    printf 'on\n%s\n' "$today" >"$state"
    # after the login's own entrance
    sleep "${FORGE_BUENOSDIAS_DELAY:-5}"
    show
    ;;
  show) show ;;
  card) card ;;
  preview) preview "${2:-}" ;;
  *)
    echo "usage: forge-buenosdias on | off | status | start | show | card | preview OUT.png" >&2
    exit 2
    ;;
esac
