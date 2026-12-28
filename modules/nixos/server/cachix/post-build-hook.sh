#!/usr/bin/env bash
set -euo pipefail
for path in $OUT_PATHS; do
  case $path in
    /nix/store/*-nixos-system-*)
      name=$(systemd-escape "${path#/nix/store/}")
      systemctl start --no-block "cachix-push@$name.service" || true
      ;;
  esac
done
