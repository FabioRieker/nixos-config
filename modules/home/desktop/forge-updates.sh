# forge-updates: are there newer revisions of the system's flake inputs?
#
#   forge-updates check   compare each GitHub input locked in
#                         /etc/nixos/flake.lock with its branch upstream
#                         (git ls-remote, no build); run nightly by a timer
#   forge-updates show    the last result as JSON
#
# The bar shows an icon only while something is newer; its popover lists the
# inputs and "Update now" opens a terminal running `update`.

flake="${NH_FLAKE:-/etc/nixos}"
out="${XDG_CACHE_HOME:-$HOME/.cache}/forge/updates.json"
mkdir -p "$(dirname "$out")"

check() {
  local lock="$flake/flake.lock" rows=() name owner repo rev ref head
  [ -r "$lock" ] || { echo '{"count": 0, "list": [], "error": "no flake.lock"}' >"$out"; return; }
  while IFS=$'\t' read -r name owner repo rev ref; do
    head=$(timeout 15 git ls-remote "https://github.com/$owner/$repo" "${ref:-HEAD}" 2>/dev/null |
      awk -v r="${ref:-HEAD}" '$2 == r || $2 == "refs/heads/" r || r == "HEAD" { print $1; exit }')
    [ -n "$head" ] && [ "$head" != "$rev" ] &&
      rows+=("$(jq -cn --arg n "$name" --arg o "$rev" --arg h "$head" '{name: $n, from: $o[0:7], to: $h[0:7]}')")
  done < <(jq -r '.nodes as $n | $n.root.inputs | to_entries[] | .key as $k
    | ($n[(.value | if type == "array" then .[-1] else . end)]) as $i
    | select($i.locked.type == "github")
    | [$k, $i.locked.owner, $i.locked.repo, $i.locked.rev, ($i.original.ref // "")] | @tsv' "$lock")
  printf '%s\n' "${rows[@]}" | jq -cs --arg t "$(date +%s)" '{count: (map(select(. != null)) | length), list: map(select(. != null)), checked: ($t | tonumber)}' >"$out"
  pkill -USR1 -f 'forge-status updates' 2>/dev/null
}

case "${1:-}" in
  check) check ;;
  show) cat "$out" 2>/dev/null || echo '{"count": 0, "list": []}' ;;
  *) echo "usage: forge-updates check|show" >&2; exit 2 ;;
esac
