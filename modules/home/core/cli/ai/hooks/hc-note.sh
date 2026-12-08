# shellcheck shell=bash
# UserPromptSubmit hook: a note another agent sent with hc ("FYI: ...") stays in the conversation and starts no run.
# Usage: ai-hc-note, with the hook's JSON on stdin.
set -euo pipefail

[ -n "${HC_TERMINAL_ID:-}" ] || exit 0
prompt=$(jq -r '.prompt // empty')
# hc types what one agent sends another as <hc from="t7 name">text</hc>.
note='^[[:space:]]*<hc from="([^"]*)"[^>]*>[[:space:]]*[Ff][Yy][Ii]:'
[[ $prompt =~ $note ]] || exit 0
jq -n --arg from "${BASH_REMATCH[1]}" '{continue: false, stopReason: "Note from \($from) kept, no run started."}'
