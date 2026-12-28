#!/usr/bin/env bash
set -euo pipefail
alert() {
  alert-send "Backup stale" "$1" 4 warning
}
now=$(date +%s)
# A dead dump job leaves old dumps restic keeps saving.
mapfile -t dumps <"$DUMP_PATHS"
for dir in "${dumps[@]}"; do
  if [ -z "$(find "$dir" -type f -print -quit 2>/dev/null)" ]; then
    alert "No dumps in $dir"
    continue
  fi
  stale=$(find "$dir" -type f -mmin +1560)
  if [ -n "$stale" ]; then
    echo "$stale"
    alert "$(wc -l <<<"$stale") dumps over 26h old in $dir"
  fi
done
# A source that stops writing leaves old files restic keeps saving.
# Skips syncthing markers, which never change.
mapfile -t fresh <"$FRESH_PATHS"
for dir in "${fresh[@]}"; do
  newest=$(find "$dir" -name '.st*' -prune -o -type f -printf '%T@\n' 2>/dev/null \
    | sort -n | tail -n 1)
  if [ -z "$newest" ]; then
    alert "No files in $dir"
  elif [ $(( now - ${newest%.*} )) -gt "$FRESH_MAX_AGE" ]; then
    alert "No new files in $dir for $(( (now - ${newest%.*}) / 3600 ))h"
  fi
done
# `|| true`: the generated job script runs with -e, so an
# unreachable or uninitialized repo would abort before alerting.
# restic's stderr goes to the journal, not /dev/null, so the
# reason an alert fired is recoverable afterwards.
newest=$(restic snapshots --json --latest 1 \
  | jq -r 'max_by(.time).time // empty' || true)
if [ -z "$newest" ]; then
  alert "$BACKUP_NAME: no snapshots, check journalctl -u $BACKUP_UNIT"
  exit 0
fi
age=$(( now - $(date -d "$newest" +%s) ))
# 26h: one daily backup plus margin for a slow run.
if [ "$age" -gt 93600 ]; then
  alert "$BACKUP_NAME: newest snapshot is $((age / 3600))h old"
fi
