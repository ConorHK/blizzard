#!/usr/bin/env bash
set -euo pipefail
state_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/sunshine-stream"

# Abort if a new stream started or someone unlocked the desk.
[ -e "$state_dir/state" ] && exit 0
pgrep -x -u "$UID" hyprlock >/dev/null || exit 0

while read -r sid _; do
  [ -n "$sid" ] || continue
  if [ "$(loginctl show-session "$sid" -p Remote --value 2>/dev/null || true)" = "yes" ]; then
    exit 0
  fi
done < <(loginctl list-sessions --no-legend)

systemctl suspend
