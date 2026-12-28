#!/usr/bin/env bash
set -euo pipefail

for _ in $(seq 50); do
  eww ping >/dev/null 2>&1 && break
  sleep 0.1
done
# SIDEBAR_OUTPUT pins the bar to one screen; unset, it opens on every screen.
if [ -n "${SIDEBAR_OUTPUT:-}" ]; then
  screens=("$SIDEBAR_OUTPUT")
else
  mapfile -t screens < <(hyprctl monitors -j | jq -r '.[].name')
fi
args=()
for screen in "${screens[@]}"; do
  args+=("sidebar:$screen" --arg "$screen:screen=$screen")
done
# A slow reply makes eww start a second daemon unless told not to.
eww --no-daemonize open-many "${args[@]}" || eww active-windows | grep -q sidebar
