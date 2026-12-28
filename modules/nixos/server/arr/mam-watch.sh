#!/usr/bin/env bash
set -euo pipefail
stamp=$MAM_DIR/state
alerted=/var/lib/mam-watch/alerted
now=$(date +%s)
seen=$(stat -c %Y "$stamp" 2>/dev/null || echo 0)
# Updater refreshes every 3h.
if (( now - seen < 4 * 3600 )); then
  if [ -e "$alerted" ]; then
    rm "$alerted"
    alert-send "MAM IP ok" "MAM accepts the VPN IP again." 3 "+1"
  fi
  exit 0
fi
[ -e "$alerted" ] && exit 0
reason=$(cat "$MAM_DIR/error" 2>/dev/null || echo "updater not running")
alert-send "MAM IP stale" "MAM torrents may fail: $reason. See podman logs mam-updater." 4 warning
touch "$alerted"
