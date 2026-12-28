# forge-audio: the headphones on the motherboard's analog output.
#
# Three outputs are placed in front of the card (filter chains in one small
# PipeWire process, the user unit forge-headphones):
#   "Auriculares (EQ · <perfil>)" the published correction for the headphones
#   "Auriculares (crossfeed)"     crossfeed, then the same EQ
#   "Auriculares (envolvente)"    7.1 -> binaural stereo, then the same EQ
#
#   forge-audio eq | crossfeed | surround | off
#                                     pick the default output (off = the card
#                                     with no processing)
#   forge-audio toggle                off -> eq -> crossfeed -> surround -> off
#   forge-audio status                eq, crossfeed, surround, off or absent
#   forge-audio profile NAME          EQ profile (see `profiles`); restarts the
#                                     unit, the sound stops for about a second
#   forge-audio profiles [json]       the profiles, the current one marked
#   forge-audio card                  node name of the card's analog output
#
# The card is found by its codec, not by a node name (the PCI address can
# change). Without the card the unit stays stopped and nothing changes.
# FORGE_HP_PROFILES: one "id|label|file|offset dB" per line, default first.

eq=forge_hp_eq
xfeed=forge_hp_crossfeed
surround=forge_hp_surround
dir="${XDG_RUNTIME_DIR:-/tmp}/forge"
state="${XDG_STATE_HOME:-$HOME/.local/state}/forge"
unit=forge-headphones.service

notify() {
  notify-send -a forge-audio -i audio-headphones -h string:x-canonical-private-synchronous:forge-audio \
    "$1" "$2" 2>/dev/null
}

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

# --- EQ profiles
profile_line() { printf '%s\n' "$FORGE_HP_PROFILES" | grep -m1 "^$1|"; }
profile_default() { printf '%s\n' "$FORGE_HP_PROFILES" | head -1 | cut -d'|' -f1; }
profile_current() {
  local p
  p=$(cat "$state/headphones-profile" 2>/dev/null)
  if [ -n "$p" ] && profile_line "$p" >/dev/null; then echo "$p"; else profile_default; fi
}
profile_label() { profile_line "$1" | cut -d'|' -f2; }

profiles() {
  local cur
  cur=$(profile_current)
  if [ "${1:-}" = json ]; then
    printf '%s\n' "$FORGE_HP_PROFILES" | jq -Rnc --arg cur "$cur" \
      '[inputs | split("|") | {id: .[0], label: .[1], active: (.[0] == $cur)}]'
    return
  fi
  printf '%s\n' "$FORGE_HP_PROFILES" | while IFS='|' read -r id label _ offset; do
    printf '%s %-14s %-14s %s dB\n' "$([ "$id" = "$cur" ] && echo '*' || echo ' ')" "$id" "$label" "$offset"
  done
}

start() {
  local target line file label gain
  if ! target=$(wait_card); then
    echo "forge-audio: no onboard analog output, nothing to do"
    exit 0
  fi
  line=$(profile_line "$(profile_current)")
  IFS='|' read -r _ label file offset <<<"$line"
  gain=$(awk -v d="$offset" 'BEGIN { printf "%.6f", 10 ^ (d / 20) }')
  mkdir -p "$dir"
  sed -e "s|@TARGET@|$target|" -e "s|@EQFILE@|$file|" -e "s|@EQLABEL@|$label|g" -e "s|@EQGAIN@|$gain|g" \
    "$FORGE_HP_CONF" >"$dir/headphones.conf"
  exec pipewire -c "$dir/headphones.conf"
}

# Volume (%) and mute of a sink, "50% no"; empty if it isn't there.
sink_state() {
  has_sink "$1" || return 0
  echo "$(pactl get-sink-volume "$1" 2>/dev/null | grep -o '[0-9]*%' | head -1) $(pactl get-sink-mute "$1" 2>/dev/null | awk '{print $2}')"
}

# A new profile means a new EQ config: the unit is restarted. If one of its
# outputs is in use the card is muted meanwhile (programs fall back to it, at
# 100 %, for that second); the outputs get their volume and the default back
# afterwards (the session manager doesn't keep the volume of these outputs).
# On the plain card nothing is heard.
profile_set() {
  local p=$1 label hw d s v m
  if ! profile_line "$p" >/dev/null; then
    echo "forge-audio: unknown profile '$p'" >&2
    profiles >&2
    return 2
  fi
  label=$(profile_label "$p")
  mkdir -p "$state"
  echo "$p" >"$state/headphones-profile"
  if ! systemctl --user -q is-active "$unit"; then
    notify "Perfil de ecualización" "$label (se aplica al conectar los auriculares)"
    return 0
  fi
  d=$(pactl get-default-sink 2>/dev/null)
  case "$d" in "$eq" | "$xfeed" | "$surround") hw=$(card) ;; *) hw= ;; esac
  declare -A saved
  for s in "$eq" "$xfeed" "$surround"; do saved[$s]=$(sink_state "$s"); done
  [ -n "$hw" ] && pactl set-sink-mute "$hw" 1
  systemctl --user restart "$unit"
  for _ in $(seq 40); do
    has_sink "$eq" && has_sink "$xfeed" && has_sink "$surround" && break
    sleep 0.25
  done
  for s in "$eq" "$xfeed" "$surround"; do
    read -r v m <<<"${saved[$s]:-${saved[$eq]}}"
    [ -n "$v" ] && pactl set-sink-volume "$s" "$v"
    [ "$m" = yes ] && pactl set-sink-mute "$s" 1
  done
  case "$d" in "$eq" | "$xfeed" | "$surround") has_sink "$d" && pactl set-default-sink "$d" ;; esac
  [ -n "$hw" ] && pactl set-sink-mute "$hw" 0
  notify "Perfil de ecualización" "$label"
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
  pactl set-sink-volume "$xfeed" 40%
  pactl set-sink-volume "$surround" 40%
  mkdir -p "$state" && touch "$state/headphones-seen"
}

status() {
  local d c
  d=$(pactl get-default-sink 2>/dev/null)
  case "$d" in
    "$eq") echo eq ;;
    "$xfeed") echo crossfeed ;;
    "$surround") echo surround ;;
    *)
      c=$(card)
      if [ -n "$c" ] && [ "$d" = "$c" ]; then echo off; elif [ -n "$c" ]; then echo other; else echo absent; fi
      ;;
  esac
}

use() {
  local sink label
  case "$1" in
    eq) sink=$eq label="Auriculares (EQ · $(profile_label "$(profile_current)"))" ;;
    crossfeed) sink=$xfeed label="Auriculares (crossfeed)" ;;
    surround) sink=$surround label="Auriculares (envolvente)" ;;
    off) sink=$(card) label="Auriculares (sin efectos)" ;;
  esac
  if [ -z "$sink" ] || ! has_sink "$sink"; then
    notify "Auriculares" "No están disponibles"
    return 1
  fi
  # Same loudness after the switch: the new output takes the current volume;
  # what sits behind it (the EQ output, the card) goes to 100 %, so volumes
  # don't stack up (the presets have headroom).
  local vol hw
  hw=$(card)
  vol=$(pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -o '[0-9]*%' | head -1)
  [ -n "$vol" ] && pactl set-sink-volume "$sink" "$vol"
  pactl set-default-sink "$sink"
  case "$1" in crossfeed | surround) pactl set-sink-volume "$eq" 100% && pactl set-sink-mute "$eq" 0 ;; esac
  [ "$1" != off ] && pactl set-sink-volume "$hw" 100%
  notify "Salida de sonido" "$label"
  return 0
}

case "${1:-}" in
  start) start ;;
  first) first ;;
  card) card ;;
  status) status ;;
  eq | crossfeed | surround | off) use "$1" ;;
  profile) profile_set "${2:-}" ;;
  profiles) profiles "${2:-}" ;;
  toggle)
    case "$(status)" in
      eq) use crossfeed ;;
      crossfeed) use surround ;;
      surround) use off ;;
      *) use eq ;;
    esac
    ;;
  *) echo "usage: forge-audio eq|crossfeed|surround|off|toggle|status|profile NAME|profiles [json]|card" >&2; exit 2 ;;
esac
