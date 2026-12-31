#!/usr/bin/env bash
set -euo pipefail

host="${USBIP_HOST:?USBIP_HOST is required}"
usb_id="${USBIP_USB_ID:?USBIP_USB_ID is required}"

find_port() {
  usbip port 2>/dev/null | awk -v id="($usb_id)" '
    /^Port [0-9]+:/ { p = $2; sub(/:$/, "", p) }
    index($0, id) { print p; exit }
  '
}

find_remote_busid() {
  usbip list -r "$host" 2>/dev/null | awk -v id="($usb_id)" '
    index($0, id) { sub(/:$/, "", $1); print $1; exit }
  '
}

detach() {
  local port
  port=$(find_port || true)
  if [ -n "$port" ]; then
    usbip detach -p "$port" 2>/dev/null || true
  fi
}

trap 'detach; exit 0' INT TERM

if [ -z "$(find_port)" ]; then
  busid=$(find_remote_busid)
  if [ -z "$busid" ]; then
    echo "USB device $usb_id not exported by $host" >&2
    exit 1
  fi
  usbip attach -r "$host" -b "$busid"
fi

while true; do
  sleep 5 &
  wait $!
  if [ -z "$(find_port)" ]; then
    echo "USB/IP port for $usb_id dropped" >&2
    exit 1
  fi
done
