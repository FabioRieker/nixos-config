# forge-audio: the headphones on the motherboard's analog output.
#
# Two outputs are placed in front of the card (filter chains in one small
# PipeWire process, the user unit forge-headphones):
#   "Auriculares (EQ)"         the published correction for the headphones
#   "Auriculares (envolvente)" 7.1 -> binaural stereo, then the same EQ
#
#   forge-audio eq | surround | off   pick the default output (off = the card
#                                     with no processing)
#   forge-audio toggle                eq -> surround -> off -> eq
#   forge-audio status                eq, surround, off or absent
#   forge-audio card                  node name of the card's analog output
#
# The card is found by its codec, not by a node name (the PCI address can
# change). Without the card the unit stays stopped and nothing changes.

eq=forge_hp_eq
surround=forge_hp_surround
dir="${XDG_RUNTIME_DIR:-/tmp}/forge"
state="${XDG_STATE_HOME:-$HOME/.local/state}/forge"

# The analog output of the card whose codec is the motherboard's one.
card() {
  pw-dump 2>/dev/null | jq -r '.[] | select(.info.props."media.class" == "Audio/Sink")
    | .info.props | select((."node.name" // "") | test("^alsa_output\\.pci-.*analog"))
    | "\(."api.alsa.pcm.card") \(."node.name")"' |
    while read -r n name; do
      grep -qs "^Codec: $FORGE_CODEC" /proc/asound/card"$n"/codec#* && echo "$name" && break
    done
}

has_sink() { pactl list short sinks 2>/dev/null | cut -f2 | grep -qx "$1"; }

wait_card() {
  local c
  for _ in $(seq 40); do
    c=$(card)
    [ -n "$c" ] && echo "$c" && return 0
    sleep 0.25
  done
  return 1
}

start() {
  local target
  if ! target=$(wait_card); then
    echo "forge-audio: no onboard analog output, nothing to do"
    exit 0
  fi
  mkdir -p "$dir"
  sed "s|@TARGET@|$target|" "$FORGE_HP_CONF" >"$dir/headphones.conf"
  exec pipewire -c "$dir/headphones.conf"
}

# First time the card shows up, the EQ output becomes the default; later the
# last choice is kept (WirePlumber remembers it).
first() {
  [ -e "$state/headphones-seen" ] && return 0
  for _ in $(seq 40); do has_sink "$eq" && break; sleep 0.25; done
  has_sink "$eq" || return 0
  # retried: the session manager may still be settling after a restart
  for _ in $(seq 20); do
    pactl set-default-sink "$eq"
    sleep 0.5
    [ "$(pactl get-default-sink 2>/dev/null)" = "$eq" ] && break
  done
  # a moderate start: the card itself stays at 100 %
  pactl set-sink-volume "$eq" 40%
  pactl set-sink-volume "$surround" 40%
  mkdir -p "$state" && touch "$state/headphones-seen"
}

status() {
  local d
  d=$(pactl get-default-sink 2>/dev/null)
  case "$d" in
    "$eq") echo eq ;;
    "$surround") echo surround ;;
    *) if [ -n "$(card)" ] && [ "$d" = "$(card)" ]; then echo off; elif [ -n "$(card)" ]; then echo other; else echo absent; fi ;;
  esac
}

use() {
  local sink label
  case "$1" in
    eq) sink=$eq label="Auriculares (EQ)" ;;
    surround) sink=$surround label="Auriculares (envolvente)" ;;
    off) sink=$(card) label="Auriculares sin procesar" ;;
  esac
  if [ -z "$sink" ] || ! has_sink "$sink"; then
    notify-send -a forge-audio -i audio-headphones "Auriculares" "No están disponibles" 2>/dev/null
    return 1
  fi
  # Same loudness after the switch: the new output takes the current volume;
  # behind the EQ outputs the card sits at 100 % (the preset has headroom).
  local vol hw
  hw=$(card)
  vol=$(pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -o '[0-9]*%' | head -1)
  [ -n "$vol" ] && pactl set-sink-volume "$sink" "$vol"
  pactl set-default-sink "$sink"
  [ "$1" != off ] && pactl set-sink-volume "$hw" 100%
  notify-send -a forge-audio -i audio-headphones -h string:x-canonical-private-synchronous:forge-audio \
    "Salida de sonido" "$label" 2>/dev/null
  return 0
}

case "${1:-}" in
  start) start ;;
  first) first ;;
  card) card ;;
  status) status ;;
  eq | surround | off) use "$1" ;;
  toggle)
    case "$(status)" in
      eq) use surround ;;
      surround) use off ;;
      *) use eq ;;
    esac
    ;;
  *) echo "usage: forge-audio eq|surround|off|toggle|status|card" >&2; exit 2 ;;
esac
