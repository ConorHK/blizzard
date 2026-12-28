#!/usr/bin/env bash
set -euo pipefail
data=$PHOTON_DATA
staging="$data.rebuild"

systemctl --user stop photon.service
rm -rf "$staging"
mv "$data" "$staging"
mkdir -p "$data"
systemctl --user start photon.service

# shellcheck disable=SC2016 # The inner sh expands PHOTON_PROBE.
if timeout 16h sh -c 'until curl -sf -o /dev/null "$PHOTON_PROBE"; do sleep 60; done'; then
  rm -rf "$staging"
else
  systemctl --user stop photon.service
  rm -rf "$data"
  mv "$staging" "$data"
  systemctl --user start photon.service
  exit 1
fi
