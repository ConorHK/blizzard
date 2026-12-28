#!/usr/bin/env bash
set -euo pipefail

# Relaunch via Hyprland so the exec dispatcher mints a fresh initial-workspace token.
if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && [ -z "${_HYPR_LAUNCH_DISPATCHED:-}" ]; then
  cmd=$(printf '%q ' "$0" "$@")
  exec hyprctl dispatch "hl.dsp.exec_cmd([==[_HYPR_LAUNCH_DISPATCHED=1 exec $cmd]==])"
fi

exec uwsm app -- "$@"
