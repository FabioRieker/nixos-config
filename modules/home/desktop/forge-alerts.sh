# forge-alerts: server alerts (ntfy) as desktop notifications.
#
# Reads ~/.config/forge/ntfy.env (private, chmod 600; see ntfy.example.env):
#   NTFY_URL=https://...   NTFY_TOPIC=...   and NTFY_TOKEN=... or NTFY_USER/NTFY_PASSWORD
# Without that file it does nothing. Priority 5 (max) becomes an urgent
# notification, 4 a normal one, the rest low.

env="${XDG_CONFIG_HOME:-$HOME/.config}/forge/ntfy.env"

case "${1:-}" in
  run)
    [ -r "$env" ] || { echo "no $env, alerts are off"; exit 0; }
    # shellcheck disable=SC1090
    set -a; . "$env"; set +a
    [ -n "${NTFY_URL:-}" ] && [ -n "${NTFY_TOPIC:-}" ] || { echo "ntfy.env needs NTFY_URL and NTFY_TOPIC"; exit 0; }
    # The credentials reach ntfy through its own environment variables
    # (exported above), never on the command line, where every process could
    # read them. NTFY_PASS is the old name of NTFY_PASSWORD.
    : "${NTFY_PASSWORD:=${NTFY_PASS:-}}"
    if [ -z "${NTFY_TOKEN:-}" ] && [ -n "${NTFY_USER:-}" ] && [ -n "$NTFY_PASSWORD" ] && [[ "$NTFY_USER" != *:* ]]; then
      NTFY_USER="$NTFY_USER:$NTFY_PASSWORD"
    fi
    export NTFY_USER NTFY_PASSWORD
    unset NTFY_PASS
    exec ntfy subscribe "${NTFY_URL%/}/$NTFY_TOPIC" "$0 show"
    ;;
  show)
    # ntfy passes the message in NTFY_* variables
    case "${NTFY_PRIORITY:-3}" in
      5) urgency=critical ;; 4) urgency=normal ;; *) urgency=low ;;
    esac
    # written down for the day's greeting card (forge-buenosdias)
    log="${XDG_CACHE_HOME:-$HOME/.cache}/forge/alerts.log"
    mkdir -p "${log%/*}"
    one() { printf %s "$1" | tr '\t\r\n' '   '; }
    printf '%s\t%s\t%s\n' "$(date +%s)" "$(one "${NTFY_TITLE:-${NTFY_TOPIC:-alert}}")" "$(one "${NTFY_MESSAGE:-}")" >>"$log"
    tail -n 200 "$log" >"$log.tmp" && mv "$log.tmp" "$log"
    notify-send -a "Server alerts" -u "$urgency" -i network-server "${NTFY_TITLE:-${NTFY_TOPIC:-Server alert}}" "${NTFY_MESSAGE:-}"
    ;;
  *) echo "usage: forge-alerts run|show" >&2; exit 2 ;;
esac
