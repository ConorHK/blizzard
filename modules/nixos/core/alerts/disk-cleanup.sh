#!/usr/bin/env bash
# Frees space: old Nix generations, then unused container images.
set -euo pipefail

read -ra gc_options <<< "$DISK_GC_OPTIONS"
nix-collect-garbage "${gc_options[@]}"
if [ "$DISK_PRUNE_IMAGES" = true ]; then podman image prune --all --force; fi

read -ra podman_users <<< "$DISK_PODMAN_USERS"
for user in "${podman_users[@]}"; do
  home=$(getent passwd "$user" | cut -d: -f6)
  runuser -u "$user" -- env HOME="$home" XDG_RUNTIME_DIR="/run/user/$(id -u "$user")" \
    podman image prune --all --force
done
