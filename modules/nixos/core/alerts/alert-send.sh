#!/usr/bin/env bash
# usage: alert-send <title> <message> [priority] [comma-tags]
set -euo pipefail

title=$1
message=$2
priority=${3:-4}
tags=${4:-warning}

NTFY_TOPIC=""
# shellcheck source=/dev/null
. "${ALERT_TOPIC_FILE:-$ALERT_TOPIC_DEFAULT}"

# The button names this host even when ALERT_HOST relays for another.
actions=$(jq -n \
  --arg action "${ALERT_ACTION:-}" \
  --arg url "$ALERT_ENDPOINT/$NTFY_TOPIC-lockdown" \
  --arg host "$ALERT_HOSTNAME" \
  '{lockdown: "Lock down", unlock: "Unlock"}[$action] as $label
   | if $label then [{action: "http", label: $label, url: $url, method: "POST", body: "\($action) \($host)", clear: true}] else [] end')

payload=$(jq -n \
  --arg topic "$NTFY_TOPIC" \
  --arg title "${ALERT_HOST:-$ALERT_HOSTNAME}: $title" \
  --arg message "$message" \
  --argjson priority "$priority" \
  --arg tags "$tags" \
  --argjson actions "$actions" \
  '{topic: $topic, title: $title, message: $message, priority: $priority, tags: ($tags | split(","))}
   + if $actions == [] then {} else {actions: $actions} end')

# Spooled under a name the drain ignores, then renamed, so an alert
# outlives an outage or a reboot and is never read half-written.
pending=$(mktemp "$ALERT_SPOOL/.pending-XXXXXX")
printf '%s\n' "$payload" > "$pending"
mv "$pending" "$ALERT_SPOOL/$(date +%s%N)-${pending##*-}.json"

alert-drain
