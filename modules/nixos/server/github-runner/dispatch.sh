#!/usr/bin/env bash
set -euo pipefail
printf 'Authorization: Bearer %s\n' "$(tr -d '[:space:]' <"$CREDENTIALS_DIRECTORY/token")" |
  curl -fsS --retry 3 --retry-all-errors --max-time 20 -H @- \
    -H 'Accept: application/vnd.github+json' -d '{"ref":"main"}' \
    https://api.github.com/repos/ConorHK/blizzard/actions/workflows/container-smoke.yml/dispatches
