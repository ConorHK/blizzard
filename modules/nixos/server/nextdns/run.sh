#!/usr/bin/env bash
set -euo pipefail
exec nextdns run \
  --config "$(cat "$CREDENTIALS_DIRECTORY/profile-id")" \
  --listen 10.100.0.1:53 \
  --control /run/nextdns/nextdns.sock \
  --cache-size 10MB \
  --report-client-info=false
