#!/usr/bin/env bash
set -euo pipefail
# Usage: restic-containers stop|start <container>...
action=$1
shift
# Keep going past a failed container; the last one sets the exit status.
rc=0
for c in "$@"; do
  rc=0
  XDG_RUNTIME_DIR=/run/user/$(id -u) systemctl --user "$action" "$c.service" || rc=$?
done
exit "$rc"
