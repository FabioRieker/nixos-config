# forge-quit [--dry-run] [--class REGEX]: quit the focused app completely
# (SUPER+SHIFT+Q; SUPER+Q only closes the window, and apps with a tray icon
# keep running after that).
#
# The app is the window's process, walked up while the parent is the same
# program, plus everything below it; when the app has a systemd scope of its
# own, helpers that left the tree (crash reporters and the like) are in it
# too. The program gets SIGTERM; what is left after 3 s gets SIGTERM, then
# SIGKILL.
# Left alone: a terminal holding more than one window, and games (anything
# run by Steam or gamescope): those only get their window closed. The
# desktop itself (Hyprland, the bar, the dock...) is never touched.
#
# --dry-run prints what would be stopped and does nothing; --class picks the
# newest window whose class matches instead of the focused one.
dry=0
re=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=1 ;;
    --class) re="$2"; shift ;;
    *) echo "usage: forge-quit [--dry-run] [--class REGEX]" >&2; exit 2 ;;
  esac
  shift
done

clients=$(hyprctl -j clients) || exit 1
if [ -n "$re" ]; then
  win=$(jq -c --arg re "$re" '[.[] | select(.class | test($re; "i"))] | sort_by(.focusHistoryID) | .[0] // empty' <<<"$clients")
else
  win=$(hyprctl -j activewindow)
fi
pid=$(jq -r '.pid // empty' <<<"$win" 2>/dev/null)
class=$(jq -r '.class // empty' <<<"$win" 2>/dev/null)
[ -n "$pid" ] && [ "$pid" -gt 1 ] 2>/dev/null || { echo "forge-quit: no window" >&2; exit 1; }

# never these, whatever the tree says
protected='^(Hyprland|systemd|dbus-daemon|dbus-broker|uwsm|waybar|eww|nwg-dock-hyprlan|swaync|swayosd-server|hypridle|hyprlock|awww-daemon|swww-daemon|pipewire|pipewire-pulse|wireplumber|xdg-desktop-por|forge-quit)$'
comm() { cat "/proc/$1/comm" 2>/dev/null; }
exe() { readlink "/proc/$1/exe" 2>/dev/null; }
ppid() { awk '{print $4}' "/proc/$1/stat" 2>/dev/null; }

close_window() {
  if [ "$dry" = 1 ]; then
    echo "action: close the window only ($1)"
  else
    hyprctl dispatch 'hl.dsp.window.close()' >/dev/null
  fi
  exit 0
}

# the program: walk up while the parent runs the same binary
root=$pid
bin=$(exe "$pid")
while :; do
  p=$(ppid "$root")
  [ -n "$p" ] && [ "$p" -gt 1 ] && [ -n "$bin" ] && [ "$(exe "$p")" = "$bin" ] || break
  root=$p
done

# games: anything with Steam's launcher or gamescope above it
a=$pid
while [ -n "$a" ] && [ "$a" -gt 1 ]; do
  case "$(comm "$a") $(tr '\0' ' ' <"/proc/$a/cmdline" 2>/dev/null)" in
    gamescope* | *steamapps/common* | *SteamLaunch* | reaper*) close_window "a game" ;;
  esac
  a=$(ppid "$a")
done
[[ "$class" =~ ^(steam_app_|gamescope) ]] && close_window "a game"

# a terminal (or any program) holding other windows too: just this one
others=$(jq --argjson p "$root" '[.[] | select(.pid == $p)] | length' <<<"$clients")
[ "$others" -gt 1 ] && close_window "$others windows share this program"

# the tree under the program
tree=$root
next=$root
while [ -n "$next" ]; do
  kids=""
  for p in $next; do kids="$kids $(cat /proc/"$p"/task/*/children 2>/dev/null)"; done
  next=$(echo $kids)
  [ -n "$next" ] && tree="$tree $next"
done

# a scope of its own: its strays too (not the session's shared one)
cg=$(sed -n 's/^0:://p' "/proc/$root/cgroup" 2>/dev/null)
case "$cg" in
  */app.slice/app-*.scope | */app.slice/*/app-*.service | */app.slice/app-*.service)
    if [ -r "/sys/fs/cgroup$cg/cgroup.procs" ]; then
      tree="$tree $(cat "/sys/fs/cgroup$cg/cgroup.procs")"
    fi
    ;;
esac
tree=$(tr ' ' '\n' <<<"$tree" | grep -E '^[0-9]+$' | sort -un)

# drop the desktop's own processes and this script's ancestry
me=$$
mine=" "
while [ -n "$me" ] && [ "$me" -gt 1 ]; do mine="$mine$me "; me=$(ppid "$me"); done
victims=""
for p in $tree; do
  [ "$p" -gt 1 ] || continue
  case "$mine" in *" $p "*) continue ;; esac
  comm "$p" | grep -Eq "$protected" && continue
  # games under it (Steam's own window): close only
  tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null | grep -q 'steamapps/common' && close_window "a game runs under it"
  victims="$victims $p"
done
case " $victims " in *" $root "*) ;; *) close_window "the program is part of the desktop" ;; esac

name=${class:-$(comm "$root")}
if [ "$dry" = 1 ]; then
  echo "app: $name (window pid $pid, program pid $root, $bin)"
  echo "cgroup: $cg"
  for p in $victims; do printf '  would stop %-8s %s\n' "$p" "$(comm "$p")"; done
  exit 0
fi

# the program first, so it can save and close its own helpers; whatever is
# left after 3 s gets SIGTERM, then SIGKILL
alive_of() { local a="" p; for p in $1; do [ -e "/proc/$p" ] && a="$a $p"; done; echo $a; }
wait_for() {
  local i
  for i in $(seq "$2"); do [ -z "$(alive_of "$1")" ] && return; sleep 0.1; done
}
kill -TERM "$root" 2>/dev/null
wait_for "$victims" 30
alive=$(alive_of "$victims")
if [ -n "$alive" ]; then
  kill -TERM $alive 2>/dev/null
  wait_for "$alive" 10
  alive=$(alive_of "$alive")
  [ -n "$alive" ] && kill -KILL $alive 2>/dev/null
fi
forge-osd message application-exit "Closed: $name" >/dev/null 2>&1 || true
