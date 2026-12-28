#!/usr/bin/env bash
# Frees space: old Nix generations, then unused container images.
set -euo pipefail

read -ra gc_options <<< "$DISK_GC_OPTIONS"
nix-collect-garbage "${gc_options[@]}"
if [ "$DISK_PRUNE_IMAGES" = true ]; then podman image prune --all --force; fi
