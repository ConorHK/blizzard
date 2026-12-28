#!/usr/bin/env bash
set -euo pipefail
# Usage: claude-merge-mcp-servers <servers.json>, whose servers win by name.

target="$HOME/.claude.json"
[ -f "$target" ] || printf '{}\n' > "$target"
jq --slurpfile servers "$1" '.mcpServers = ((.mcpServers // {}) + $servers[0])' "$target" > "$target.tmp"
mv "$target.tmp" "$target"
