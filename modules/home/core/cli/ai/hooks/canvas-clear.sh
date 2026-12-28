#!/usr/bin/env bash
set -euo pipefail
# SessionEnd hook: empties the canvas sidebar, so the next session in this terminal starts with none.
# Usage: ai-canvas-clear, with the hook's JSON on stdin.

[ -n "${HC_TERMINAL_ID:-}" ] && command -v herdr-show >/dev/null || exit 0
herdr-show --clear >/dev/null 2>&1 || true
