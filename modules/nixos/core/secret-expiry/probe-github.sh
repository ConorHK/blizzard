#!/usr/bin/env bash
# usage: probe-github TOKEN_FILE; prints the expiry, exits 3 if GitHub rejects the token.
set -euo pipefail

api=${GITHUB_API:-https://api.github.com}
[ -r "$1" ] || exit 2
# Raw token, or nix.conf access-tokens.
token=$(sed -n 's/.*github\.com=\([^ ]*\).*/\1/p' "$1" | head -n 1)
if [ -z "$token" ]; then token=$(tr -d '[:space:]' <"$1"); fi

headers=$(mktemp)
status=$(printf 'Authorization: Bearer %s\n' "$token" \
  | curl -sS --retry 3 --retry-all-errors --max-time 20 -o /dev/null -D "$headers" -w '%{http_code}' \
      -H @- "$api/rate_limit") || exit 2
case $status in
  200)
    sed -n 's/^github-authentication-token-expiration: *\(.*[^[:space:]]\)[[:space:]]*$/\1/Ip' "$headers" \
      | head -n 1
    ;;
  401)
    echo "GitHub rejects the token."
    exit 3
    ;;
  *)
    echo "GitHub answered HTTP $status" >&2
    exit 2
    ;;
esac
