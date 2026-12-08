# shellcheck shell=bash
# SessionStart hook: labels the herdr-core terminal with the session, so herdr-resume can reopen it and Ovis can show the chat.
# Usage: ai-session-label, with the hook's JSON on stdin.
set -euo pipefail

[ -n "${HC_TERMINAL_ID:-}" ] && command -v hc >/dev/null || exit 0
input=$(cat)
harness=${AI_HARNESS:-claude}
# pi is reopened by its session file, Claude Code by its session id.
case $harness in
pi) session=$(jq -r '.transcript_path // empty' <<<"$input") ;;
*) session=$(jq -r '.session_id // empty' <<<"$input") ;;
esac
[ -n "$session" ] || exit 0
# Its stdout would land in the model's context.
hc label "$HC_TERMINAL_ID" "$harness.session=$session" >/dev/null 2>&1 || true
