#!/usr/bin/env bash
# usage: zed-alert SUBJECT < report
set -euo pipefail

subject=$1
report=$(head -c 3000)
priority=4
# Resilvers report even when healthy.
case $subject in
  *" resilver_finish event "*) priority=3 ;;
esac
alert-send "ZFS" "$subject"$'\n\n'"$report" "$priority" warning
