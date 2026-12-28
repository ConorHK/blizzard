#!/usr/bin/env bash
# usage: dns-sync [--doit], run inside the repo
set -euo pipefail

root=$(git rev-parse --show-toplevel)
DESEC_TOKEN=$(age -d -i "$root/.secrets/age-yubikey-identity.pub" \
  "$root/modules/dns/secrets/desec-token.age")
export DESEC_TOKEN
# Dry run unless --doit is passed.
octodns-sync --config-file "$OCTODNS_CONFIG" "$@"
