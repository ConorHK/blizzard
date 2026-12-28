# Shared MCP servers as Antigravity's, which have no type field, with the antigravity fields winning.
map_values(. as $server | ($server | del(.approve, .pi, .claude, .antigravity, .type)) + ($server.antigravity // {}))
