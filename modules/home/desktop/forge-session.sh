# forge-session: reopen your apps after logging in, on the workspaces they
# were on (and with their size, for floating ones).
#
#   forge-session save      remember the open apps (every 2 minutes, a timer)
#   forge-session restore   start them again (at login, when turned on)
#   forge-session toggle | status   on/off, from the control centre
#
# Games, dialogs, the drop-down terminal and popups are left out, and each
# app is started once (browsers and editors reopen their own windows).

state="${XDG_STATE_HOME:-$HOME/.local/state}/forge"
file="$state/session.json"
flag="${XDG_CONFIG_HOME:-$HOME/.config}/forge/session-restore"
mkdir -p "$state" "$(dirname "$flag")"

skip='^(steam_app_[0-9]+|gamescope|forge-dropterm|xdg-desktop-portal.*|org\.kde\.polkit.*|hyprpolkitagent|pavucontrol|nm-connection-editor|Rofi|)$|\.exe$'

save() {
  hyprctl -j clients 2>/dev/null | jq -c --arg skip "$skip" '
    [.[] | select(.mapped and (.class | test($skip) | not) and (.workspace.id > 0) and (.title != ""))
      | {class, pid, ws: .workspace.id, floating, at, size}]
    | group_by(.class) | map(min_by(.ws))' >"$file.tmp" && [ -s "$file.tmp" ] && mv "$file.tmp" "$file"
  # the program each one runs, from its process: only the program's name,
  # never its arguments (they can hold tokens, URLs or file names)
  local tmp
  tmp=$(jq -c '.[]' "$file" | while read -r w; do
    pid=$(jq -r .pid <<<"$w")
    cmd=$(tr '\0' '\n' <"/proc/$pid/cmdline" 2>/dev/null | head -1)
    cmd=$(basename "${cmd:-}" 2>/dev/null)
    cmd=${cmd#.} cmd=${cmd%-wrapped} # Nix wrappers: .kitty-wrapped -> kitty
    jq -c --arg c "$cmd" '. + {cmd: $c}' <<<"$w"
  done | jq -cs .)
  [ -n "$tmp" ] && echo "$tmp" >"$file"
}

launch_cmd() {
  # prefer the app's desktop entry (it survives updates); else its command
  local class="$1" cmd="$2" d id
  for d in ${XDG_DATA_DIRS//:/ } "$HOME/.local/share"; do
    id=$(grep -lixF "StartupWMClass=$class" "$d"/applications/*.desktop 2>/dev/null | head -1)
    [ -z "$id" ] && [ -f "$d/applications/$class.desktop" ] && id="$d/applications/$class.desktop"
    [ -n "$id" ] && { echo "gtk-launch $(basename "$id" .desktop)"; return; }
  done
  # a saved command from before is cut down to its program name too
  cmd="${cmd%% *}"
  echo "${cmd##*/}"
}

restore() {
  [ -e "$flag" ] && [ -s "$file" ] || return 0
  jq -c '.[]' "$file" | while read -r w; do
    class=$(jq -r .class <<<"$w")
    hyprctl -j clients | jq -e --arg c "$class" '.[] | select(.class == $c)' >/dev/null && continue
    cmd=$(launch_cmd "$class" "$(jq -r '.cmd // ""' <<<"$w")")
    [ -n "$cmd" ] || continue
    rules=$(jq -r '"workspace = \"\(.ws) silent\"" + (if .floating then ", float = true, size = \"\(.size[0]) \(.size[1])\", move = \"\(.at[0]) \(.at[1])\"" else "" end)' <<<"$w")
    hyprctl dispatch "hl.dsp.exec_cmd(\"$(sed 's/\\/\\\\/g; s/"/\\"/g' <<<"$cmd")\", { $rules })" >/dev/null
  done
}

case "${1:-}" in
  save) save ;;
  restore) restore ;;
  toggle) if [ -e "$flag" ]; then rm -f "$flag"; else touch "$flag"; fi ;;
  status) [ -e "$flag" ] && echo on || echo off ;;
  *) echo "usage: forge-session save|restore|toggle|status" >&2; exit 2 ;;
esac
