# forge-alerts: server alerts (ntfy) as desktop notifications.
#
# Reads ~/.config/forge/ntfy.env (private, chmod 600; see ntfy.example.env):
#   NTFY_URL=https://...   NTFY_TOPIC=...   and NTFY_TOKEN=... or NTFY_USER/NTFY_PASS
# Without that file it does nothing. Priority 5 (max) becomes an urgent
# notification, 4 a normal one, the rest low.

env="${XDG_CONFIG_HOME:-$HOME/.config}/forge/ntfy.env"

case "${1:-}" in
  run)
    [ -r "$env" ] || { echo "no $env, alerts are off"; exit 0; }
    set -a; . "$env"; set +a
    [ -n "${NTFY_URL:-}" ] && [ -n "${NTFY_TOPIC:-}" ] || { echo "ntfy.env needs NTFY_URL and NTFY_TOPIC"; exit 0; }
    auth=()
    if [ -n "${NTFY_TOKEN:-}" ]; then auth=(-k "$NTFY_TOKEN")
    elif [ -n "${NTFY_USER:-}" ]; then auth=(-u "$NTFY_USER:${NTFY_PASS:-}"); fi
    exec ntfy subscribe "${auth[@]}" "${NTFY_URL%/}/$NTFY_TOPIC" "$0 show"
    ;;
  show)
    # ntfy passes the message in NTFY_* variables
    case "${NTFY_PRIORITY:-3}" in
      5) urgency=critical ;; 4) urgency=normal ;; *) urgency=low ;;
    esac
    notify-send -a "Server alerts" -u "$urgency" -i network-server "${NTFY_TITLE:-${NTFY_TOPIC:-Server alert}}" "${NTFY_MESSAGE:-}"
    ;;
  *) echo "usage: forge-alerts run|show" >&2; exit 2 ;;
esac
