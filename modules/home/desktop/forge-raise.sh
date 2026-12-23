# forge-raise CLASS-REGEX COMMAND...: focus the newest window whose class
# matches (case-insensitive), switching workspace; launch COMMAND if none.
# Bound to SUPER+ALT+1..9 in forge-desktop.lua.
re="$1"
shift
addr=$(hyprctl -j clients | jq -r --arg re "$re" \
  '[.[] | select(.class | test($re; "i"))] | sort_by(.focusHistoryID) | .[0].address // empty')
if [ -n "$addr" ]; then
  hyprctl dispatch "hl.dsp.focus({window = \"address:$addr\"})" >/dev/null
else
  setsid -f "$@" >/dev/null 2>&1
fi
