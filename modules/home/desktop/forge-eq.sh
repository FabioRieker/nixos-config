# forge-eq: equaliser presets for the current output, chosen in the sound
# popover. A preset is a small PipeWire filter chain (biquad filters, no
# extra app) run as the user unit forge-eq; it shows up as an "EQ" output
# placed in front of the real device and becomes the default. "Flat" stops
# it and gives the real device back.
#
#   forge-eq set flat|music|movies|games
#   forge-eq get          the active preset

dir="${XDG_RUNTIME_DIR:-/tmp}/forge"
mkdir -p "$dir"
cur="$dir/eq-preset"
dev_file="$dir/eq-device"

# low shelf, mid peak, high shelf: frequency (Hz), Q, gain (dB)
bands() {
  case "$1" in
    music) echo "100 0.7 3.0  3000 1.0 -1.0  10000 0.7 2.5" ;;
    movies) echo "80 0.7 2.0  2500 0.9 3.0  9000 0.7 1.0" ;;
    games) echo "120 0.7 2.0  3200 1.1 2.5  8000 0.7 1.5" ;;
  esac
}

real_sink() {
  local d
  d=$(pactl get-default-sink 2>/dev/null)
  if [ "$d" = forge_eq ]; then cat "$dev_file" 2>/dev/null; else echo "$d"; fi
}

set_preset() {
  local p="$1" sink
  sink=$(real_sink)
  systemctl --user stop forge-eq.service 2>/dev/null
  if [ "$p" = flat ] || [ -z "$(bands "$p")" ]; then
    [ -n "$sink" ] && pactl set-default-sink "$sink"
    echo flat >"$cur"
    return
  fi
  echo "$sink" >"$dev_file"
  read -r f1 q1 g1 f2 q2 g2 f3 q3 g3 <<<"$(bands "$p")"
  cat >"$dir/eq.conf" <<CONF
context.properties = { log.level = 0 }
context.spa-libs = { audio.convert.* = audioconvert/libspa-audioconvert support.* = support/libspa-support }
context.modules = [
  { name = libpipewire-module-rt flags = [ ifexists nofail ] }
  { name = libpipewire-module-protocol-native }
  { name = libpipewire-module-client-node }
  { name = libpipewire-module-adapter }
  { name = libpipewire-module-filter-chain
    args = {
      node.description = "EQ ($p)"
      media.name = "EQ ($p)"
      filter.graph = {
        nodes = [
          { type = builtin name = low label = bq_lowshelf control = { "Freq" = $f1 "Q" = $q1 "Gain" = $g1 } }
          { type = builtin name = mid label = bq_peaking control = { "Freq" = $f2 "Q" = $q2 "Gain" = $g2 } }
          { type = builtin name = high label = bq_highshelf control = { "Freq" = $f3 "Q" = $q3 "Gain" = $g3 } }
        ]
        links = [ { output = "low:Out" input = "mid:In" } { output = "mid:Out" input = "high:In" } ]
      }
      audio.channels = 2
      audio.position = [ FL FR ]
      capture.props = { node.name = "forge_eq" media.class = Audio/Sink }
      playback.props = { node.name = "forge_eq_out" node.passive = true target.object = "$sink" node.dont-reconnect = true }
    }
  }
]
CONF
  systemd-run --user --quiet --collect --unit=forge-eq --description="Equaliser preset" \
    "$(command -v pipewire)" -c "$dir/eq.conf"
  for _ in $(seq 40); do pactl list short sinks | grep -q $'\tforge_eq\t' && break; sleep 0.05; done
  pactl set-default-sink forge_eq
  echo "$p" >"$cur"
}

case "${1:-}" in
  set) set_preset "${2:-flat}" ;;
  get) if systemctl --user -q is-active forge-eq.service; then cat "$cur" 2>/dev/null || echo flat; else echo flat; fi ;;
  real) real_sink ;;
  *) echo "usage: forge-eq set flat|music|movies|games | get" >&2; exit 2 ;;
esac
