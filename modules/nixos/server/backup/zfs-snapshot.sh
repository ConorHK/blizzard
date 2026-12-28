#!/usr/bin/env bash
set -euo pipefail
# SNAP_DATASETS holds "dataset=mountpoint" pairs sorted by dataset.
read -ra datasets <<<"$SNAP_DATASETS"
read -ra containers <<<"$PAUSE_CONTAINERS"

user_ctl() {
  for c in "${containers[@]}"; do
    systemctl --user -M containers@ "$1" "$c.service"
  done
}

for pair in "${datasets[@]}"; do
  ds=${pair%%=*}
  mp=${pair#*=}
  if mountpoint -q "$SNAP_ROOT$mp"; then umount "$SNAP_ROOT$mp"; fi
  if zfs list -H -t snapshot "$ds@$SNAP_NAME" >/dev/null 2>&1; then
    zfs destroy "$ds@$SNAP_NAME"
  fi
done
user_ctl stop
trap 'user_ctl start' EXIT
# One command per pool, since zfs snapshot cannot span pools.
declare -A by_pool=()
pools=()
for pair in "${datasets[@]}"; do
  ds=${pair%%=*}
  pool=${ds%%/*}
  [ -n "${by_pool[$pool]+set}" ] || pools+=("$pool")
  by_pool[$pool]+=" $ds@$SNAP_NAME"
done
for pool in "${pools[@]}"; do
  read -ra snaps <<<"${by_pool[$pool]}"
  zfs snapshot "${snaps[@]}"
done
user_ctl start
trap - EXIT
# Explicit mounts; .zfs automounts expire mid-backup.
for pair in "${datasets[@]}"; do
  ds=${pair%%=*}
  mp=${pair#*=}
  mkdir -p "$SNAP_ROOT$mp"
  mount.zfs "$ds@$SNAP_NAME" "$SNAP_ROOT$mp"
done
