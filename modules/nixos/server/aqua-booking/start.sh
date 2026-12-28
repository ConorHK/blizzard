#!/usr/bin/env bash
set -euo pipefail
exec aqua-booking \
  --config "$AQUA_CONFIG" \
  --secrets "$CREDENTIALS_DIRECTORY/secrets" "$@"
