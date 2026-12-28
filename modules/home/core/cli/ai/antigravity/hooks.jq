# The shared hooks as Antigravity's, each run through ai-antigravity-adapter; Antigravity matches its own tool names, so every tool hook runs and the adapter matches Claude Code's.
def native: {
  SessionStart: "SessionStart",
  UserPromptSubmit: "PreInvocation",
  PreToolUse: "PreToolUse",
  PostToolUse: "PostToolUse",
  Stop: "Stop"
};
def handler($event): {
  type: "command",
  command: (["ai-antigravity-adapter", $event, (.matcher // ""), (if .interactive then "1" else "0" end), (if .async then "1" else "0" end), .command] | @sh)
} + (if .timeout then { timeout } else {} end);
{
  ai: (
    reduce (to_entries[] | select(native[.key] != null and .value != [])) as $entry ({};
      ($entry.value | map(handler($entry.key))) as $handlers
      | .[native[$entry.key]] += (if $entry.key | IN("PreToolUse", "PostToolUse") then [{ matcher: "*", hooks: $handlers }] else $handlers end)
    )
  )
}
