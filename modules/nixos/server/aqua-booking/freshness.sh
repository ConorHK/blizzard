#!/usr/bin/env bash
set -euo pipefail
stamp=/var/lib/aqua-booking/last_run
alert() {
  alert-send "Gym booking stale" "$1" 4 warning
}
if [ ! -e "$stamp" ]; then
  alert "aqua-booking has never completed a run — check journalctl -u aqua-booking"
  exit 0
fi
age=$(( $(date +%s) - $(stat -c %Y "$stamp") ))
# 24h: the 07:00 run plus an hour of slack before this 08:00 check.
if [ "$age" -gt 86400 ]; then
  alert "no completed booking run in $((age / 3600))h — the 07:00 timer did not fire"
fi
