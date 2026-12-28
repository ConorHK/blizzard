# Shared MCP servers as a piece of pi-mcp-adapter's config: approve becomes approveTools, and the pi fields win.
{
  mcpServers: map_values(
    . as $server
    | ($server | del(.approve, .pi, .claude, .antigravity))
      + (if $server | has("approve") then { approveTools: $server.approve } else {} end)
      + ($server.pi // {})
  )
}
