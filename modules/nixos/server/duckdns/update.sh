#!/usr/bin/env bash
set -euo pipefail
token="$(cat "$CREDENTIALS_DIRECTORY/token")"
# Empty ip= => DuckDNS uses the request source IP (this host's WAN IP).
# DuckDNS answers a 502 about once a day; curl retries those.
resp="$(curl -fsS --retry 4 --retry-delay 15 --max-time 20 \
  "https://www.duckdns.org/update?domains=$DUCKDNS_DOMAIN&token=$token&ip=")"
echo "duckdns: $DUCKDNS_DOMAIN.duckdns.org -> $resp"
[ "$resp" = "OK" ]
