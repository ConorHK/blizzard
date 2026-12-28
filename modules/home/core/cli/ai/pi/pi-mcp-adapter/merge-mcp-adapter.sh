#!/usr/bin/env bash
set -euo pipefail
# Usage: pi-merge-mcp-adapter <config.json>, whose servers and settings win by name.

target="$HOME/.pi/agent/mcp-adapter.json"
mkdir -p "$(dirname "$target")"
[ -f "$target" ] || printf '{}\n' > "$target"
jq --slurpfile cfg "$1" '
  .mcpServers = ((.mcpServers // {}) + $cfg[0].mcpServers)
  | .settings = ((.settings // {}) + $cfg[0].settings)
' "$target" > "$target.tmp"
mv "$target.tmp" "$target"
