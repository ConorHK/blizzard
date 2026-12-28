#!/usr/bin/env bash
# usage: probe-cachix TOKEN_FILE; prints the expiry, exits 3 if the token cannot push.
set -euo pipefail

api=${CACHIX_API:-https://app.cachix.org/api/v1}
[ -r "$1" ] || exit 2
token=$(<"$1")

# JWT payloads are unpadded base64url.
payload=$(cut -d. -f2 <<<"$token" | tr '_-' '/+')
while (( ${#payload} % 4 )); do payload+="="; done
exp=$(base64 -d <<<"$payload" 2>/dev/null | jq -r '.exp // empty' 2>/dev/null || true)

# A bad token reads as anonymous.
response=$(printf 'Authorization: Bearer %s\n' "$token" \
  | curl -fsS --retry 3 --retry-all-errors --max-time 20 -H @- "$api/cache/$CACHIX_CACHE") || exit 2
permission=$(jq -r .permission <<<"$response")
case $permission in
  Write | Admin) ;;
  *)
    echo "Cannot push to $CACHIX_CACHE: permission $permission."
    exit 3
    ;;
esac
if [ -n "$exp" ]; then date -u -d "@$exp" '+%F %T UTC'; fi
