# forge-osd: on-screen indicators (swayosd) for volume, the microphone,
# Caps Lock / Num Lock and game mode, drawn in the bar's colours.
#
#   forge-osd start                 the swayosd server, as the user unit forge-osd
#   forge-osd reload                read the style again (new wallpaper colours)
#   forge-osd up|down|mute          output volume (5 % steps)
#   forge-osd mic                   microphone mute
#   forge-osd caps|num              lock keys (bound on key release)
#   forge-osd message ICON TEXT     anything else (game mode)

cfg="${XDG_CONFIG_HOME:-$HOME/.config}/swayosd"
running() { systemctl --user -q is-active forge-osd.service; }

start() {
  running && return
  # GSK_RENDERER=cairo: a small pill drawn on the CPU looks the same, and
  # GTK no longer loads the Vulkan drivers (~60 MB less)
  systemd-run --user --quiet --collect --unit=forge-osd --slice=app-graphical.slice \
    --setenv=GSK_RENDERER=cairo \
    --description="On-screen indicators" "$(command -v swayosd-server)" --style "$cfg/style.css" --top-margin 0.85
  for _ in $(seq 20); do running && break; sleep 0.05; done
}

c() { running || start; swayosd-client "$@" >/dev/null 2>&1; }

case "${1:-}" in
  start) start ;;
  reload) running && systemctl --user kill --kill-whom=main -s HUP forge-osd.service; exit 0 ;;
  restart) systemctl --user stop forge-osd.service 2>/dev/null; start ;;
  up) c --output-volume +5; forge-sound volume ;;
  down) c --output-volume -5; forge-sound volume ;;
  mute) c --output-volume mute-toggle ;;
  mic) c --input-volume mute-toggle ;;
  caps) c --caps-lock ;;
  num) c --num-lock ;;
  message) c --custom-icon "$2" --custom-message "$3" ;;
  *) echo "usage: forge-osd start|reload|up|down|mute|mic|caps|num|message ICON TEXT" >&2; exit 2 ;;
esac
