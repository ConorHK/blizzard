#!/usr/bin/env bash
# usage: echo text | clip [SLOT] to write, clip [SLOT] to read
set -euo pipefail

slot="${1:-default}"
url="${CLIP_URL:-$CLIP_DEFAULT_URL}/$slot"

# Only a pipe or a file on stdin means write; anything else reads,
# so a stray `< /dev/null` cannot wipe the slot.
if [ -p /dev/stdin ] || [ -f /dev/stdin ]; then
  curl -fsS -T - "$url"
  exit
fi

# Body to a file, so an empty slot reads as a sentence, not curl's 404.
body=$(mktemp)
trap 'rm -f "$body"' EXIT
code=$(curl -sS -o "$body" -w '%{http_code}' "$url")

case "$code" in
  200) cat "$body" ;;
  404) echo "clip: slot '$slot' is empty" >&2; exit 1 ;;
  *) echo "clip: server returned $code" >&2; exit 1 ;;
esac
