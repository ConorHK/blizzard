# Shared MCP servers as Claude Code's user-scope servers, with the claude fields winning.
map_values(. as $server | ($server | del(.approve, .pi, .claude, .antigravity)) + ($server.claude // {}))
