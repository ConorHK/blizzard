#!/usr/bin/env bash
set -euo pipefail
CACHIX_AUTH_TOKEN=$(<"$CREDENTIALS_DIRECTORY/cachix-token")
export CACHIX_AUTH_TOKEN
cachix push "$CACHIX_CACHE" "/nix/store/$1"
