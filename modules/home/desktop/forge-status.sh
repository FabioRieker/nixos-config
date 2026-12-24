# forge-status: the bar's status modules. Each mode is a waybar custom
# module that keeps running and prints one JSON line per change:
#
#   forge-status sunshine   game streaming: idle, or a Moonlight client is on
#   forge-status system     CPU / RAM / GPU load and GPU temperature (3 s),
#                           plus system health every 30 s (disks, temperatures,
#                           failed services, the last automatic update); the
#                           pill gets a small dot when something needs a look
#   forge-status servers    reachability of your own services (60 s)
#   forge-status updates    newer flake inputs (forge-updates), when any
#   forge-status batteries  a headset or Bluetooth device below 20 %
#   forge-status game       game mode is on
#   forge-status rec        OBS recording or streaming, with elapsed time
#
# The popovers read the same state through `eww update`, pushed from here,
# so nothing is polled twice. Service URLs are private and live outside the
# repo, in ~/.config/forge/services.toml (see services.example.toml).

cfg="${XDG_CONFIG_HOME:-$HOME/.config}"
state="${XDG_CACHE_HOME:-$HOME/.cache}/forge"
mkdir -p "$state"
e() { eww -c "$cfg/eww" "$@" >/dev/null 2>&1; }
live() { eww -c "$cfg/eww" ping >/dev/null 2>&1; }
g() { printf '<span font_family="Symbols Nerd Font Mono">%s</span>' "$1"; }
out() { jq -cn --arg t "$1" --arg c "$2" --arg tt "${3:-}" '{text: $t, class: $c, tooltip: $tt}'; }

sunshine() {
  local active=0 line
  emit() {
    if [ "$active" -gt 0 ]; then
      out "$(g "󰄙")" streaming "Streaming to Moonlight"
    else
      out "$(g "󰄘")" idle "Sunshine ready"
    fi
    live && e update sunshine="$(jq -cn --argjson a "$active" '{active: $a}')"
  }
  # replay this run of the service, then follow it
  while read -r line; do
    case "$line" in
      *"CLIENT CONNECTED"*) active=$((active + 1)) ;;
      *"CLIENT DISCONNECTED"*) [ "$active" -gt 0 ] && active=$((active - 1)) ;;
      *"Started Self-hosted game stream"*) active=0 ;;
    esac
  done < <(journalctl --user -u sunshine.service -b -o cat --no-pager 2>/dev/null | grep -E "CLIENT (DIS)?CONNECTED|Started Self-hosted")
  emit
  journalctl --user -u sunshine.service -f -n 0 -o cat 2>/dev/null |
    while read -r line; do
      case "$line" in
        *"CLIENT CONNECTED"*) active=$((active + 1)) ;;
        *"CLIENT DISCONNECTED"*) [ "$active" -gt 0 ] && active=$((active - 1)) ;;
        *"Started Self-hosted game stream"*) active=0 ;;
        *) continue ;;
      esac
      emit
    done
}

# System health, read every 30 s by `system` (cheap: df, sysfs, two
# systemctl calls and a small JSON file). Needs attention: a disk at 85 % or
# more, a failed service, or a failed automatic update.
health() {
  local disks cpu_t="" f n failed ufailed upd
  disks=$(df -P / /games 2>/dev/null | awk 'NR > 1 && !seen[$6]++ { printf "%s\t%d\t%.1f\t%.1f\n", $6, $5, $3 / 1048576, $2 / 1048576 }' |
    jq -Rsc 'split("\n") | map(select(. != "") | split("\t") | {mount: .[0], pct: (.[1] | tonumber), used: .[2], size: .[3], warn: ((.[1] | tonumber) >= 85)})')
  # CPU temperature from the first CPU sensor there is (none inside a VM)
  for f in /sys/class/hwmon/hwmon*; do
    n=$(cat "$f/name" 2>/dev/null)
    case "$n" in k10temp | zenpower | coretemp | cpu_thermal) cpu_t=$(($(cat "$f/temp1_input" 2>/dev/null || echo 0) / 1000)); break ;; esac
  done
  # inside a VM the sensor stays on the host, which can hand its reading
  # over in /run/forge-host/cputemp (degrees, refreshed within two minutes)
  host=/run/forge-host/cputemp
  if [ -z "$cpu_t" ] && [ -n "$(find "$host" -newermt '-2 min' 2>/dev/null)" ]; then
    cpu_t=$(tr -dc 0-9 <"$host" | head -c 3)
  fi
  failed=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | paste -sd, -)
  ufailed=$(systemctl --user --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | paste -sd, -)
  upd=$(cat /var/lib/forge-autoupdate/status.json 2>/dev/null || echo '{}')
  jq -cn --argjson d "${disks:-[]}" --arg ct "$cpu_t" --argjson gt "${1:-0}" --arg f "$failed" --arg uf "$ufailed" --argjson u "$upd" '
    ([$f, $uf] | map(select(. != "")) | join(",") | split(",") | map(select(. != ""))) as $units
    | {disks: $d, cputemp: (if $ct == "" then null else ($ct | tonumber) end), gputemp: $gt,
       failed: $units, update: $u,
       attention: (($d | any(.warn)) or ($units | length > 0) or ($u.state == "failed"))}'
}

system() {
  # One long-running nvidia-smi reports every 3 s (instead of a new process
  # per tick). The last 40 samples (2 minutes) of each meter are kept so the
  # popover's charts are full the moment it opens. Paused in game mode.
  local u1 t1 u2 t2 cpu gpu temp vu vt mem vram hc="" hm="" hg="" hv="" ht="" line last="" tick=0 hj="" warn=false
  local lock="${XDG_RUNTIME_DIR:-/tmp}/forge/gamemode"
  push() { local h="$1 $2"; set -- $h; [ $# -gt 40 ] && shift $(($# - 40)); echo "$*"; }
  read -r u1 t1 < <(awk '/^cpu /{print $2+$3+$4+$7+$8, $2+$3+$4+$5+$6+$7+$8}' /proc/stat)
  {
    nvidia-smi --query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total \
      --format=csv,noheader,nounits -lms 3000 2>/dev/null ||
      while sleep 3; do echo "0, 0, 0, 1"; done
  } | while IFS=', ' read -r gpu temp vu vt; do
    [ -e "$lock" ] && continue
    read -r u2 t2 < <(awk '/^cpu /{print $2+$3+$4+$7+$8, $2+$3+$4+$5+$6+$7+$8}' /proc/stat)
    cpu=$(((u2 - u1) * 100 / ((t2 - t1) > 0 ? (t2 - t1) : 1)))
    u1=$u2 t1=$t2
    mem=$(awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{printf "%d %.1f %.1f", (t-a)*100/t, (t-a)/1048576, t/1048576}' /proc/meminfo)
    gpu=${gpu:-0} temp=${temp%.*} vt=${vt:-1}
    [ "$vt" -gt 0 ] 2>/dev/null || vt=1
    vram=$((${vu:-0} * 100 / vt))
    read -r -a m <<<"$mem"
    hc=$(push "$hc" "$cpu") hm=$(push "$hm" "${m[0]}") hg=$(push "$hg" "$gpu")
    hv=$(push "$hv" "$vram") ht=$(push "$ht" "${temp:-0}")
    if [ $((tick % 10)) -eq 0 ]; then
      hj=$(health "${temp:-0}")
      warn=$(jq -r '.attention' <<<"$hj")
      live && e update health="$hj"
    fi
    tick=$((tick + 1))
    line=$(out "$(g "󰻠") $(printf '%2d' "$cpu")%  $(g "󰢮") $(printf '%2d' "$gpu")%$([ "$warn" = true ] && printf '<span size="small" rise="3000" foreground="#ffb340"> ●</span>')" "$([ "${temp:-0}" -ge 80 ] && echo hot || { [ "$warn" = true ] && echo warn || echo ok; })" "")
    [ "$line" != "$last" ] && echo "$line" && last=$line
    live && e update system="$(jq -cn --argjson c "$cpu" --argjson m "${m[0]}" --arg mu "${m[1]}" --arg mt "${m[2]}" \
      --argjson gp "$gpu" --argjson gt "${temp:-0}" --argjson vu "${vu:-0}" --argjson vt "$vt" --argjson vr "$vram" \
      --arg hc "$hc" --arg hm "$hm" --arg hg "$hg" --arg hv "$hv" --arg ht "$ht" '
      def h: split(" ") | map(select(. != "") | tonumber);
      {cpu: $c, mem: $m, memtxt: "\($mu) / \($mt) GB", gpu: $gp, temp: $gt, vram: $vr,
       vramtxt: "\(($vu / 1024 * 10 | floor) / 10) / \(($vt / 1024 * 10 | floor) / 10) GB",
       h: {cpu: ($hc | h), mem: ($hm | h), gpu: ($hg | h), vram: ($hv | h), temp: ($ht | h)}}')"
  done
}

services_file="$cfg/forge/services.toml"
probe_all() {
  # Each [services] entry is  Name = "url"  or
  #   Name = { url = "https://...", paused_when_pc = true }
  # 2xx, 3xx and 401 count as up. A service marked paused_when_pc is stopped
  # on purpose while this PC runs: no answer is shown as paused (grey) and
  # left out of the summary.
  local rows=() name url paused code t ms st worst=ok
  while IFS=$'\t' read -r name url paused; do
    [ -n "$name" ] && [ -n "$url" ] || continue
    read -r code t < <(curl -s -o /dev/null -m 4 -w '%{http_code} %{time_total}' "$url" 2>/dev/null)
    ms=$(awk -v t="${t:-0}" 'BEGIN{printf "%d", t*1000}')
    case "$code" in
      2* | 3* | 401) st=up; [ "$ms" -gt 1500 ] && st=slow ;;
      *) st=down; [ "$paused" = 1 ] && st=paused ;;
    esac
    [ "$st" = slow ] && [ "$worst" = ok ] && worst=warn
    [ "$st" = down ] && worst=down
    rows+=("$(jq -cn --arg n "$name" --arg u "$url" --arg s "$st" --argjson ms "$ms" --arg c "${code:-000}" '{name: $n, url: $u, state: $s, ms: $ms, code: $c}')")
  done < <(python3 -c '
import sys, tomllib
with open(sys.argv[1], "rb") as f:
    services = tomllib.load(f).get("services", {})
for name, v in services.items():
    if isinstance(v, str):
        v = {"url": v}
    print(name, v.get("url", ""), 1 if v.get("paused_when_pc") else 0, sep="\t")
' "$services_file" 2>/dev/null)
  printf '%s\n' "${rows[@]}" | jq -cs --arg w "$worst" '{worst: $w, list: .}' >"$state/services.json"
}

servers() {
  while :; do
    if [ -f "$services_file" ]; then
      probe_all
      local w n
      w=$(jq -r .worst "$state/services.json")
      n=$(jq -r '[.list[] | select(.state == "down")] | length' "$state/services.json")
      out "$(g "󰒋")" "$w" "$([ "$n" -gt 0 ] && echo "$n down" || echo "all up")"
      live && e update servers="$(cat "$state/services.json")"
    else
      out "" none
    fi
    sleep 60
  done
}

updates() {
  # the nightly check's result; the icon shows only when something is newer
  trap ':' USR1
  while :; do
    local n
    n=$(forge-updates show | jq -r '.count // 0')
    if [ "${n:-0}" -gt 0 ]; then
      out "$(g "󰚰")" available "$n updates"
    else
      out "" none
    fi
    sleep 1800 &
    wait $!
  done
}

batteries() {
  # Bluetooth devices (upower) and a USB headset (headsetcontrol): the bar
  # shows a small icon only when one is below 20 %; the control centre shows
  # them all.
  while :; do
    local list low
    list=$({
      upower -e 2>/dev/null | grep -v -e DisplayDevice -e line_power -e '/battery_BAT' | while read -r d; do
        # the line naming the section (mouse, keyboard, headset, gaming-input,
        # phone...) is the device type, for its icon
        upower -i "$d" | awk -F': *' '
          /model:/ { m = $2 } /percentage:/ { p = $2 + 0 } /native-path:/ { n = $2 }
          /^  [a-z][a-z-]*$/ { t = $0; gsub(/ /, "", t) }
          END { if (p > 0) printf "{\"name\": \"%s\", \"level\": %d, \"type\": \"%s\"}\n", (m != "" ? m : n), p, t }'
      done
      headsetcontrol -b -o json 2>/dev/null | jq -c '.devices[]? | select(.battery.level >= 0) | {name: .product, level: .battery.level, type: "headset"}'
    } | jq -cs '.')
    low=$(jq -r '[.[] | select(.level < 20)] | map("\(.name) \(.level)%") | join(", ")' <<<"${list:-[]}")
    if [ -n "$low" ]; then
      out "$(g "󱊢")" low "Low battery: $low"
    else
      out "" none
    fi
    live && e update batteries="${list:-[]}"
    sleep 60
  done
}

game() {
  trap ':' USR1
  while :; do
    if [ "$(forge-gamemode status)" = on ]; then
      out "$(g "󰊗")" on "Game mode is on"
    else
      out "" none
    fi
    sleep 600 &
    wait $!
  done
}

rec() {
  # OBS is recording when it holds an output file open for writing, and
  # streaming when it has an RTMP connection (port 1935). No OBS, no module.
  trap ':' USR1
  local rs="${XDG_RUNTIME_DIR:-/tmp}/forge-record"
  while :; do
    local pid f start secs kind=""
    if [ -s "$rs" ] && kill -0 "$(head -1 "$rs")" 2>/dev/null; then
      kind=rec
      start=$(sed -n 3p "$rs")
    fi
    pid=$(pgrep -x obs | head -1)
    if [ -z "$kind" ] && [ -n "$pid" ]; then
      f=$(find "/proc/$pid/fd" -lname '*.mkv' -o -lname '*.mp4' -o -lname '*.mov' -o -lname '*.flv' 2>/dev/null | head -1)
      if [ -n "$f" ]; then
        kind=rec
        start=$(stat -Lc %W "$f" 2>/dev/null)
        [ "${start:-0}" -le 0 ] && start=$(stat -c %Y "/proc/$pid/fd")
      elif ss -tnp state established '( dport = :1935 )' 2>/dev/null | grep -q "pid=$pid,"; then
        kind=live
        start=${live_start:-$(date +%s)}
        live_start=$start
      else
        live_start=""
      fi
    fi
    if [ -n "$kind" ]; then
      secs=$(($(date +%s) - start))
      out "$(g "󰑊") $(printf '%d:%02d' $((secs / 60)) $((secs % 60)))" "$kind" \
        "$([ "$kind" = rec ] && echo Recording || echo Streaming)"
      sleep 1
    else
      out "" none
      sleep 3 &
      wait $!
    fi
  done
}

case "${1:-}" in
  sunshine | system | servers | rec | updates | batteries | game) "$1" ;;
  probe) probe_all; cat "$state/services.json" ;;
  *) echo "usage: forge-status sunshine|system|servers|rec|updates|batteries|game|probe" >&2; exit 2 ;;
esac
