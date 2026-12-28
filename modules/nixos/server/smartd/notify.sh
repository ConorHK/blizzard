#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
. "$NTFY_TOPIC_FILE"
curl -fsS https://ntfy.sh \
  -H "Content-Type: application/json" \
  -d "$(jq -n \
    --arg topic "$NTFY_TOPIC" \
    --arg msg "$SMARTD_MESSAGE" \
    --arg dev "${SMARTD_DEVICESTRING:-unknown}" \
    --arg host "$HOST_NAME" \
    '{topic: $topic, title: "SMART warning on \($host) (\($dev))", message: $msg, priority: 5, tags: ["rotating_light"]}')"
