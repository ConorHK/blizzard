#!/usr/bin/env bash
# Runs lockdown on or off when an ntfy button names this host.
set -euo pipefail

NTFY_TOPIC=""
# shellcheck source=/dev/null
. "$LOCKDOWN_TOPIC_FILE"

since=/var/lib/lockdown-listen/since
url="$LOCKDOWN_ENDPOINT/$NTFY_TOPIC-lockdown/json"
if [ -s "$since" ]; then url="$url?since=$(cat "$since")"; fi

# Read from stdin so the topic stays out of the process list.
curl -sSN --fail --connect-timeout 10 -K - <<< "url = \"$url\"" \
  | jq --unbuffered -r 'select(.event == "message") | [.id, .message] | @tsv' \
  | while IFS=$'\t' read -r id message; do
      printf '%s' "$id" > "$since"
      case $message in
        "lockdown $LOCKDOWN_HOST") lockdown on < /dev/null ;;
        "unlock $LOCKDOWN_HOST") lockdown off < /dev/null ;;
        *) ;;
      esac
    done
