#!/usr/bin/env bash
# usage: acl-sync [--doit], run inside the repo
set -euo pipefail

root=$(git rev-parse --show-toplevel)
key=$(age -d -i "$root/.secrets/age-yubikey-identity.pub" \
  "$root/modules/tailnet/secrets/tailscale-api-key.age")
api=https://api.tailscale.com/api/v2/tailnet/-/acl
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Key via stdin config, never argv.
ts() {
  printf 'user = "%s:"\n' "$key" | curl -sS -K - "$@"
}

ts -f -D "$tmp/headers" -H 'Accept: application/json' -o "$tmp/live.json" "$api"
etag=$(grep -i '^etag:' "$tmp/headers" | cut -d' ' -f2- | tr -d '\r')

if diff -u --label live --label nix \
     <(jq -S . "$tmp/live.json") <(jq -S . "$POLICY_FILE"); then
  echo "Live policy already matches."
  exit 0
fi

ts -H 'Content-Type: application/json' \
  --data-binary @"$POLICY_FILE" "$api/validate" > "$tmp/validate.json"
jq -r '.data[]?.warnings[]? | "warning: \(.)"' "$tmp/validate.json"
if jq -e '(.message // "") != "" or any(.data[]?; (.errors // []) != [])' \
     "$tmp/validate.json" > /dev/null; then
  jq . "$tmp/validate.json"
  echo "Tailscale rejected the policy." >&2
  exit 1
fi
echo "Policy and tests pass validation."

# Dry run unless --doit is passed.
if [ "${1:-}" != "--doit" ]; then
  exit 0
fi
# If-Match refuses to clobber edits made since the diff.
ts -f -H 'Content-Type: application/json' -H "If-Match: $etag" \
  --data-binary @"$POLICY_FILE" -o /dev/null "$api"
echo "Policy applied."
