#!/usr/bin/env bash
set -euo pipefail

read -r -a export_ids <<< "${USBIP_EXPORT_IDS:-}"
[ "${#export_ids[@]}" -gt 0 ] || exit 0

list_output=$(usbip list -p -l 2>/dev/null || true)

for usb_id in "${export_ids[@]}"; do
  while IFS= read -r busid; do
    [ -n "$busid" ] || continue
    driver=""
    if [ -L "/sys/bus/usb/devices/$busid/driver" ]; then
      driver=$(basename "$(readlink "/sys/bus/usb/devices/$busid/driver")")
    fi
    if [ "$driver" = "usbip-host" ]; then
      continue
    fi
    usbip bind -b "$busid"
  done < <(
    printf '%s\n' "$list_output" \
      | awk -F'#' -v target="usbid=$usb_id" '$2 == target { sub(/^busid=/, "", $1); print $1 }'
  )
done
