# Claude Code asks before a tool an ask rule names, in every permission mode; a server that only reads is allowed whole.
(
  [to_entries[] | .key as $name | .value.approve | select(type == "array") | .[] | "mcp__\($name)__\(.)"]
) as $ask
| [to_entries[] | select(.value.approve == false) | "mcp__\(.key)__*"] as $allow
| { permissions: ({ allow: $allow } + (if $ask == [] then {} else { ask: $ask } end)) }
