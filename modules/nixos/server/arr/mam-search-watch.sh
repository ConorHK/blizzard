#!/usr/bin/env bash
set -euo pipefail
alerted=/var/lib/mam-search-watch/alerted
api=$PROWLARR_API
key=$(xmlstarlet sel -t -v /Config/ApiKey "$PROWLARR_CONFIG") || exit 1

# Gatus already alerts when Prowlarr is down.
indexers=$(curl -fsS -m 30 -H "X-Api-Key: $key" "$api/indexer") || exit 0
mam=$(jq -c 'first(.[] | select(.implementation == "MyAnonamouse")) // empty' <<<"$indexers")

if [ -z "$mam" ]; then
  reason="no MyAnonamouse indexer in Prowlarr"
else
  out=$(curl -sS -m 90 -H "X-Api-Key: $key" -H 'Content-Type: application/json' \
    -d "$mam" -w '\n%{http_code}' "$api/indexer/test") || true
  code=${out##*$'\n'}
  if [ "$code" = 200 ]; then
    if [ -e "$alerted" ]; then
      rm "$alerted"
      alert-send "MAM search ok" "Prowlarr can search MAM again." 3 "+1"
    fi
    exit 0
  fi
  reason=$(jq -r '[.[]?.errorMessage] | join("; ")' <<<"${out%$'\n'*}" 2>/dev/null) || true
  reason=${reason:-HTTP $code}
fi

[ -e "$alerted" ] && exit 0
alert-send "MAM search down" "Prowlarr cannot search MAM: $reason. Renew mam_id in Prowlarr." 4 warning
touch "$alerted"
