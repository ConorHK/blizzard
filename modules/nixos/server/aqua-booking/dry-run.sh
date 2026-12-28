#!/usr/bin/env bash
set -uo pipefail
# Anchor on a cursor taken before the run: a finished oneshot reports an
# empty InvocationID, and keying off that replayed every earlier run.
cursor=$(journalctl -n 1 --show-cursor 2>/dev/null \
  | sed -n 's/^-- cursor: //p')
rc=0
systemctl start aqua-booking-dry-run.service || rc=$?
journalctl --sync
if [ -n "$cursor" ]; then
  journalctl --after-cursor "$cursor" \
    -u aqua-booking-dry-run.service -o cat --no-pager
else
  journalctl -u aqua-booking-dry-run.service \
    -o cat --no-pager --since "-1min"
fi
exit "$rc"
