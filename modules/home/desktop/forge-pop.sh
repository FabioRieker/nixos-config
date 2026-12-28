# forge-pop: the bar's popovers (sound, network, Bluetooth, calendar).
#
#   forge-pop toggle NAME   open NAME under the pointer's bar item, or close it
#   forge-pop close         close every popover
#   forge-pop audio|bt|net  state as JSON, polled by eww while a popover is open
#   forge-pop <action> ...  the buttons and sliders (see the case below)
#
# Popovers are eww layer-shell windows. A transparent full-screen window
# behind them closes them on any click outside, and a Hyprland submap closes
# them on Escape. The x position follows the pointer, in logical pixels.

GAP=0  # window top below the bar (layer-shell already skips its exclusive zone);
       # the bubble sits 10 px lower, inside the window's shadow margin
SIDE=37 # transparent margin left and right of the bubble, for its shadow
EDGE=13
cfg="${XDG_CONFIG_HOME:-$HOME/.config}/eww"
e() { eww -c "$cfg" "$@"; }

width_of() {
  case "$1" in
    sound) echo 418 ;; bluetooth) echo 396 ;; network) echo 374 ;; calendar) echo 363 ;;
    system) echo 396 ;; servers) echo 374 ;; sunshine) echo 374 ;; cc) echo 557 ;; updates) echo 374 ;; *) echo 374 ;;
  esac
}

# every popover window; the media pill (window "media") stays open
POPOVERS="sound network bluetooth calendar system servers sunshine cc updates mediapop closer"
# close only the open ones, in one call (closing each by name took ~200 ms)
close_popovers() {
  local open=() w
  for w in $(e active-windows 2>/dev/null | cut -d: -f1); do
    case " $POPOVERS " in *" $w "*) open+=("$w") ;; esac
  done
  [ ${#open[@]} -gt 0 ] && e close "${open[@]}" >/dev/null 2>&1
  return 0
}

# the open popover, for the spectrum (forge-visualizer), which reads it
# without asking eww
popfile="${XDG_RUNTIME_DIR:-/tmp}/forge/pop"
note_pop() { mkdir -p "${popfile%/*}" && echo "$1" >"$popfile"; }

close_all() {
  e update pop=""
  note_pop ""
  close_popovers
  hyprctl dispatch 'hl.dsp.submap("reset")' >/dev/null 2>&1
}

toggle() {
  local name="$1" w cx mw mx mon x
  if [ "$(e get pop 2>/dev/null)" = "$name" ]; then
    close_all
    return
  fi
  e ping >/dev/null 2>&1 || { e daemon >/dev/null 2>&1 && for _ in $(seq 50); do e ping >/dev/null 2>&1 && break; sleep 0.05; done; }
  close_popovers
  w=$(width_of "$name")
  # The cursor is in global coordinates; the popover is placed on the
  # focused monitor, relative to its own corner.
  read -r mon mx mw < <(hyprctl -j monitors | jq -r '[.[] | select(.focused)][0] | "\(.name) \(.x) \((.width / .scale) | floor)"')
  cx=$(hyprctl -j cursorpos | jq '.x | floor')
  cx=$((cx - mx))
  x=$((cx - w / 2))
  [ "$x" -lt "$EDGE" ] && x=$EDGE
  [ $((x + w)) -gt $((mw - EDGE)) ] && x=$((mw - EDGE - w))
  # Show the bubble first with the values from last time, then refresh them:
  # gathering them takes ~250 ms, which made every click feel slow.
  # pop is set after opening: it starts the popover's polls, which would
  # otherwise run before the window appears
  wx=$((x - SIDE)); [ "$wx" -lt 0 ] && wx=0
  e open "$name" --screen "$mon" --pos "${wx}x${GAP}"
  e open closer --screen "$mon"
  e update pop="$name"
  note_pop "$name"
  hyprctl dispatch 'hl.dsp.submap("forgepop")' >/dev/null 2>&1
  case "$name" in
    cc) e update cc="$(cc)" audio="$(audio)" ;;
    sound) e update audio="$(audio)" ;;
    bluetooth) e update bt="$(bt)" ;;
    network) e update net="$(net)" ;;
    updates) e update updates="$(forge-updates show)" ;;
    servers) [ -s "$HOME/.cache/forge/services.json" ] && e update servers="$(cat "$HOME/.cache/forge/services.json")" ;;
  esac
}

audio() {
  local sink src eq hp
  sink=$(forge-eq real 2>/dev/null || pactl get-default-sink 2>/dev/null)
  eq=$(forge-eq get 2>/dev/null || echo flat)
  src=$(pactl get-default-source 2>/dev/null)
  # headphone EQ profiles (forge-audio), only while its outputs exist
  hp='[]'
  pactl list short sinks 2>/dev/null | cut -f2 | grep -qx forge_hp_eq && hp=$(forge-audio profiles json 2>/dev/null || echo '[]')
  jq -cn --arg sink "$sink" --arg src "$src" --arg eq "$eq" --argjson hp "$hp" \
    --argjson sinks "$(pactl -f json list sinks 2>/dev/null || echo '[]')" \
    --argjson srcs "$(pactl -f json list sources 2>/dev/null || echo '[]')" '
    def vol: ((.volume | to_entries | map(.value.value_percent | rtrimstr("%") | tonumber) | add) / ((.volume | length) | if . == 0 then 1 else . end) | floor);
    ($sinks | map(select(.name == $sink))[0] // {}) as $s |
    ($srcs | map(select(.name == $src))[0] // {}) as $m |
    {
      vol: (if $s.volume then ($s | vol) else 0 end),
      muted: ($s.mute // false),
      mic: (if $m.volume then ($m | vol) else 0 end),
      micmuted: ($m.mute // false),
      hasmic: ($m.name != null),
      sinks: [$sinks[] | select(.name != "forge_eq") | {name, desc: .description, active: (.name == $sink)}],
      outdesc: (($sinks | map(select(.name == $sink))[0].description) // ""),
      eq: $eq,
      hp: $hp
    }'
}

bt() {
  local powered devs
  powered=$(bluetoothctl show 2>/dev/null | awk '/Powered:/ {print $2; exit}')
  devs=$(bluetoothctl devices Paired 2>/dev/null | while read -r _ mac name; do
    c=$(bluetoothctl info "$mac" 2>/dev/null | awk '/Connected:/ {print $2; exit}')
    jq -cn --arg mac "$mac" --arg name "$name" --arg c "$c" '{mac: $mac, name: $name, connected: ($c == "yes")}'
  done | jq -cs .)
  jq -cn --arg p "${powered:-no}" --argjson d "${devs:-[]}" '{available: ($p != ""), powered: ($p == "yes"), devices: $d}'
}

net() {
  nmcli -t -f NAME,TYPE,DEVICE,STATE connection show --active 2>/dev/null |
    grep -v ':lo:' | grep -v 'loopback' | head -1 |
    jq -cR 'split(":") | {name: .[0], type: (if (.[1] | test("wireless")) then "wifi" else "ethernet" end), device: .[2], up: true}' |
    grep . || echo '{"up": false, "name": "", "type": "ethernet", "device": ""}'
}

# live throughput of the active device, from the kernel counters: the rate
# since the previous call (the popover polls every 2 s while open)
human() { awk -v b="$1" 'BEGIN { split("B/s KB/s MB/s GB/s", u, " "); i = 1; while (b >= 1000 && i < 4) { b /= 1000; i++ } printf (i == 1 ? "%.0f %s" : "%.1f %s"), b, u[i] }'; }
speed() {
  local dev rx tx now f="${XDG_RUNTIME_DIR:-/tmp}/forge-netspeed" prx ptx pnow drx dtx
  dev=$(ip route show default 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit }}')
  [ -n "$dev" ] && [ -r "/sys/class/net/$dev/statistics/rx_bytes" ] || { echo '{"down": "-", "up": "-"}'; return; }
  rx=$(<"/sys/class/net/$dev/statistics/rx_bytes") tx=$(<"/sys/class/net/$dev/statistics/tx_bytes") now=$(date +%s%N)
  read -r prx ptx pnow 2>/dev/null <"$f"
  echo "$rx $tx $now" >"$f"
  if [ -z "$pnow" ] || [ "$now" -le "$pnow" ]; then echo '{"down": "0 B/s", "up": "0 B/s"}'; return; fi
  drx=$(((rx - prx) * 1000000000 / (now - pnow))) dtx=$(((tx - ptx) * 1000000000 / (now - pnow)))
  jq -cn --arg d "$(human "$drx")" --arg u "$(human "$dtx")" '{down: $d, up: $u}'
}

# quick settings for the control centre
cc() {
  local wifi wifihw dnd game night focus
  wifihw=$(nmcli -t -f WIFI-HW radio 2>/dev/null)
  wifi=$(nmcli -t -f WIFI radio 2>/dev/null)
  dnd=$(swaync-client -D 2>/dev/null || echo false)
  game=$(forge-gamemode status 2>/dev/null)
  focus=$(forge-focus status 2>/dev/null)
  night=$(hyprctl hyprsunset temperature 2>/dev/null | tr -dc 0-9)
  session=$(forge-session status 2>/dev/null)
  corners=on
  [ "$(cat "${XDG_CONFIG_HOME:-$HOME/.config}/forge/hotcorners" 2>/dev/null)" = off ] && corners=off
  phone=$(timeout 2 kdeconnect-cli -a --id-only 2>/dev/null | grep -c .)
  sounds=$(forge-sound status 2>/dev/null)
  rec=off
  [ -s "${XDG_RUNTIME_DIR:-/tmp}/forge-record" ] && rec=on
  # the connection in use (type and name), for the Network toggle
  link=$(nmcli -t -f TYPE,STATE,CONNECTION device 2>/dev/null | grep -m1 -E '^(ethernet|wifi):connected:')
  jq -cn --arg wh "$wifihw" --arg w "$wifi" --arg d "$dnd" --arg g "$game" --arg fo "${focus:-off}" --arg n "${night:-6500}" --arg s "$session" --arg r "$rec" --arg hc "$corners" --arg so "${sounds:-on}" --argjson ph "${phone:-0}" \
    --arg link "$link" --argjson bt "$(bt)" --argjson ncount "$(swaync-client -c 2>/dev/null || echo 0)" '{
      nettype: ($link | split(":")[0]), netname: ($link | split(":")[2:] | join(":")),
      wifihw: ($wh != "missing" and $wh != ""), wifi: ($w == "enabled"),
      bt: ($bt.powered // false), btavail: ($bt.available // false),
      dnd: ($d == "true"), game: ($g == "on"), focus: ($fo != "off"), night: (($n | tonumber) < 5500),
      notifications: $ncount, session: ($s == "on"), rec: ($r == "on"), corners: ($hc == "on"), sounds: ($so == "on"), phone: $ph
    }'
}

refresh() { e update audio="$(audio)" bt="$(bt)" net="$(net)"; }

# A toggle shows its new state at once (eww only runs a click's command for
# a short while, and reading the real state back takes ~0.15 s); the real
# state is read again once the change is made.
flip() { e update cc="$(e get cc 2>/dev/null | jq -c --arg k "$1" '.[$k] = (.[$k] | not)' 2>/dev/null || cc)"; }

case "${1:-}" in
  toggle) toggle "$2" ;;
  close) close_all ;;
  audio) audio ;;
  bt) bt ;;
  net) net ;;
  speed) speed ;;
  cc) cc ;;
  wifi) nmcli radio wifi "$([ "$(nmcli -t -f WIFI radio)" = enabled ] && echo off || echo on)"; e update cc="$(cc)" ;;
  bt-toggle) flip bt; bluetoothctl power "$([ "$(bt | jq -r .powered)" = true ] && echo off || echo on)" >/dev/null; e update cc="$(cc)" ;;
  dnd) flip dnd; swaync-client -d >/dev/null; e update cc="$(cc)" ;;
  game) flip game; forge-gamemode toggle; e update cc="$(cc)" ;;
  focus) flip focus; forge-focus toggle; e update cc="$(cc)" ;;
  refresh-cc) [ "$(e get pop 2>/dev/null)" = cc ] && e update cc="$(cc)" ;;
  night)
    flip night
    if [ "$(hyprctl hyprsunset temperature | tr -dc 0-9)" -lt 5500 ]; then
      # back to neutral by temperature: after `identity` hyprsunset still
      # reports the old warm value, so the toggle read "on" for ever
      hyprctl hyprsunset temperature 6500 >/dev/null
    else
      hyprctl hyprsunset temperature 4200 >/dev/null
    fi
    e update cc="$(cc)"
    ;;
  session) flip session; forge-session toggle; e update cc="$(cc)" ;;
  sounds) flip sounds; forge-sound toggle; e update cc="$(cc)" ;;
  corners)
    flip corners
    f="${XDG_CONFIG_HOME:-$HOME/.config}/forge/hotcorners"
    mkdir -p "$(dirname "$f")"
    if [ "$(cat "$f" 2>/dev/null)" = off ]; then echo on >"$f"; else echo off >"$f"; fi
    e update cc="$(cc)"
    ;;
  eq) forge-eq set "$2"; e update audio="$(audio)" ;;
  # restarts the headphone outputs (~1 s), longer than eww lets a click run
  hp-profile) setsid -f forge-audio profile "$2" >/dev/null 2>&1 ;;
  notifications) close_all; swaync-client -op -sw >/dev/null ;;
  set-volume) pactl set-sink-volume @DEFAULT_SINK@ "$(printf '%.0f' "$2")%"; e update audio="$(audio)" ;;
  mute) pactl set-sink-mute @DEFAULT_SINK@ toggle; e update audio="$(audio)" ;;
  set-mic) pactl set-source-volume @DEFAULT_SOURCE@ "$(printf '%.0f' "$2")%"; e update audio="$(audio)" ;;
  mic-mute) pactl set-source-mute @DEFAULT_SOURCE@ toggle; e update audio="$(audio)" ;;
  set-sink) pactl set-default-sink "$2"; e update audio="$(audio)" ;;
  bt-power) bluetoothctl power "$([ "$(bt | jq -r .powered)" = true ] && echo off || echo on)" >/dev/null; refresh ;;
  bt-device)
    if bluetoothctl info "$2" | grep -q 'Connected: yes'; then bluetoothctl disconnect "$2"; else bluetoothctl connect "$2"; fi >/dev/null
    refresh
    ;;
  launch) close_all; shift; setsid -f "$@" >/dev/null 2>&1 ;;
  *) echo "usage: forge-pop toggle NAME | close" >&2; exit 2 ;;
esac
