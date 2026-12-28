#!/usr/bin/env bash
set -euo pipefail

# One sender at a time, or the inline drain and the timer post the same file twice.
exec 9>"$ALERT_SPOOL/.lock"
flock -n 9 || exit 0

# -mmin rather than -mtime, which counts whole days and would keep these two.
find "$ALERT_SPOOL" -name '*.json' -mmin +1440 -print -delete

for alert in "$ALERT_SPOOL"/*.json; do
  [ -e "$alert" ] || break

  code=$(curl -sS -o /dev/null -w '%{http_code}' \
           --connect-timeout 5 --max-time 20 \
           -H "Content-Type: application/json" \
           --data-binary @"$alert" "$ALERT_ENDPOINT") || code=000

  case $code in
    2*)
      rm -f "$alert"
      ;;
    408 | 429)
      echo "ntfy is throttling, alerts stay queued in $ALERT_SPOOL"
      break
      ;;
    4*)
      echo "ntfy rejected $alert with HTTP $code, dropping it"
      rm -f "$alert"
      ;;
    *)
      echo "ntfy unreachable, alerts stay queued in $ALERT_SPOOL"
      break
      ;;
  esac
done
