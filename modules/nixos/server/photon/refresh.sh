#!/usr/bin/env bash
set -euo pipefail

data=$PHOTON_DATA
staging="$data.rebuild"
backup="$data.previous"
container="photon-refresh"
build_timeout=${PHOTON_BUILD_TIMEOUT:-57600}
poll_interval=${PHOTON_POLL_INTERVAL:-60}
start_timeout=${PHOTON_START_TIMEOUT:-300}
start_poll_interval=${PHOTON_START_POLL_INTERVAL:-5}

# Rootless podman writes files under subordinate UIDs that host rm cannot unlink.
remove_dir() {
  podman unshare rm -rf -- "$1"
}

cleanup() {
  podman rm -f "$container" >/dev/null 2>&1 || true
  remove_dir "$staging"
}
trap cleanup EXIT

podman rm -f "$container" >/dev/null 2>&1 || true
remove_dir "$staging"
mkdir -p "$staging"

podman run -d \
  --name "$container" \
  --security-opt=no-new-privileges \
  -p "127.0.0.1:${PHOTON_STAGING_PORT}:2322" \
  -v "$staging:/photon/data" \
  -e REGION=planet \
  -e IMPORT_MODE=jsonl \
  -e REVERSE_ONLY=TRUE \
  "$PHOTON_IMAGE" >/dev/null

deadline=$((SECONDS + build_timeout))
until curl -sf -o /dev/null "$PHOTON_STAGING_PROBE"; do
  status=$(podman inspect -f '{{.State.Status}}' "$container" 2>/dev/null || echo missing)
  if [ "$status" != "running" ]; then
    echo "staging container stopped ($status) before becoming ready" >&2
    podman logs --tail 50 "$container" >&2 || true
    exit 1
  fi
  if ((SECONDS >= deadline)); then
    echo "staging rebuild timed out after ${build_timeout}s" >&2
    podman logs --tail 50 "$container" >&2 || true
    exit 1
  fi
  sleep "$poll_interval"
done

# Flush the Lucene index cleanly before swapping directories.
podman stop -t 60 "$container" >/dev/null 2>&1 || true
podman rm -f "$container" >/dev/null 2>&1 || true

systemctl --user stop photon.service
remove_dir "$backup"
if [ -e "$data" ]; then
  mv "$data" "$backup"
fi
mv "$staging" "$data"
systemctl --user start photon.service

deadline=$((SECONDS + start_timeout))
until curl -sf -o /dev/null "$PHOTON_PROBE"; do
  if ((SECONDS >= deadline)); then
    echo "live photon failed to start on rebuilt index; rolling back" >&2
    systemctl --user stop photon.service
    remove_dir "$data"
    if [ -e "$backup" ]; then
      mv "$backup" "$data"
    fi
    systemctl --user start photon.service
    exit 1
  fi
  sleep "$start_poll_interval"
done

remove_dir "$backup"
