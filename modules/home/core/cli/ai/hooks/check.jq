# Checks merged hook fragments against the shared events and fields, and drops what is set to its default.
def events: ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Stop", "SessionEnd"];
def fields: ["command", "matcher", "async", "interactive", "timeout"];
with_entries(
  if .key | IN(events[]) then . else error("ai hooks: \(.key) is not a shared event") end
  | .value |= map(
      if (.command | type) != "string" then error("ai hooks: a hook needs a command string") end
      | if (keys - fields) != [] then error("ai hooks: unknown field \(keys - fields | join(", ")) on \(.command)") end
      | with_entries(select(.value != null and .value != false))
    )
)
| with_entries(select(.value != []))
