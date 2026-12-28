#!/usr/bin/env bash
# usage: disk-check MOUNT...
set -euo pipefail

state=/var/lib/disk-alerts

usage() {
  df --output=pcent "$1" | tail -n1 | tr -dc '0-9'
}

mounts=("$@")
full=()
for mount in "${mounts[@]}"; do
  if [ "$(usage "$mount")" -ge "$DISK_THRESHOLD" ]; then
    full+=("$mount")
  fi
done
if [ ${#full[@]} -gt 0 ]; then
  disk-cleanup
fi

for mount in "${mounts[@]}"; do
  pct=$(usage "$mount")
  stamp="$state/$(systemd-escape --path "$mount")"
  if [ "$pct" -lt "$DISK_THRESHOLD" ] || [ "$DISK_PAGE" != true ]; then
    rm -f "$stamp"
    continue
  fi
  # Once a day while it stays full.
  if [ -z "$(find "$stamp" -mmin -1440 2>/dev/null)" ]; then
    alert-send "Disk full" "$mount at $pct% after cleanup" 4 floppy_disk
    touch "$stamp"
  fi
done
