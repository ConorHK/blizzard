#!/usr/bin/env bash
set -euo pipefail
url=$1
limit=$2
state=${STATE_DIRECTORY:?}/failures
failures=$(cat "$state" 2>/dev/null || echo 0)

if curl -fsS --max-time 10 -o /dev/null "$url"; then
  if (( failures >= limit )); then
    alert-send "Monitor back" "gatus answers again." 3 "+1"
  fi
  rm -f "$state"
  exit 0
fi

failures=$(( failures + 1 ))
echo "$failures" >"$state"
# Page once per outage.
if (( failures == limit )); then
  alert-send "Monitor down" "No answer from $url for $limit checks." 4 warning
fi
