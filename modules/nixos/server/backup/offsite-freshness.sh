#!/usr/bin/env bash
set -euo pipefail
last=$(cat "$STATUS_FILE" 2>/dev/null || echo 0)
days=$(( ($(date +%s) - last) / 86400 ))
if [ "$days" -gt "$MAX_AGE_DAYS" ]; then
  alert-send "Offsite backup stale" "Last offsite run $days days ago; plug the drive into $HOST_NAME" 3 warning
fi
