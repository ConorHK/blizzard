# shellcheck shell=bash
# Merges our MCP servers and hooks into Antigravity's own files, which the IDE also edits.
# Usage: antigravity-merge-config <mcp-servers.json> <hooks.json>
dir="$HOME/.gemini/config"
mkdir -p "$dir"

put() {
  target="$dir/$1"
  [ -f "$target" ] || printf '{}\n' >"$target"
  jq --slurpfile ours "$2" "$3" "$target" >"$target.tmp"
  mv "$target.tmp" "$target"
}

# shellcheck disable=SC2016
put mcp_config.json "$1" '.mcpServers = ((.mcpServers // {}) + $ours[0])'
# shellcheck disable=SC2016
put hooks.json "$2" '. + $ours[0]'
