#!/usr/bin/env bash
set -euo pipefail
# Runs one shared hook for Antigravity: native event JSON in, Claude Code's hook protocol to the command, native reply out.
# Usage: ai-antigravity-adapter <event> <matcher> <interactive> <async> <command>
event=$1 matcher=$2 interactive=$3 async=$4 command=$5
input=$(cat)

reply() {
  if [ -n "${1:-}" ]; then printf '%s\n' "$1"; else printf '{}\n'; fi
  exit 0
}

if [ "$interactive" = 1 ] &&
  [ "$(jq -r '(.rootConversationId // .conversationId) == .conversationId' <<<"$input")" != true ]; then
  reply
fi

# PreInvocation fires before every model call, so a prompt counts once, when its text first shows up.
if [ "$event" = UserPromptSubmit ]; then
  state="${XDG_RUNTIME_DIR:-/tmp}/ai-antigravity-prompts"
  mkdir -p "$state"
  key=$(jq -r '.conversationId // "none"' <<<"$input" | tr -c 'A-Za-z0-9_-' _)
  prompt=$(jq -r '.lastUserInput // ""' <<<"$input" | sha256sum | cut -d' ' -f1)
  [ "$(cat "$state/$key" 2>/dev/null)" = "$prompt" ] && reply
  printf '%s' "$prompt" >"$state/$key"
fi

claude=$(jq -c --arg event "$event" '
  def tool:
    (.toolCall.args // {}) as $a
    | .toolCall.name as $n
    | if $n == "run_command" then {name: "Bash", input: {command: $a.CommandLine}}
      elif $n == "read_file" then {name: "Read", input: {file_path: ($a.Path // $a.AbsolutePath)}}
      elif $n == "write_file" then {name: "Write", input: {file_path: ($a.Path // $a.TargetFile), content: $a.Content}}
      elif $n == "edit_file" then {name: "Edit", input: {file_path: ($a.Path // $a.TargetFile)}}
      elif $n == "search_web" then {name: "WebSearch", input: {query: $a.Query}}
      elif $n == "call_mcp_tool" then {name: "mcp__\($a.ServerName)__\($a.ToolName)", input: ($a.Arguments // {})}
      else {name: $n, input: {}}
      end
    | .input = $a + .input;
  {
    hook_event_name: $event,
    session_id: (.rootConversationId // .conversationId),
    transcript_path: .transcriptPath,
    cwd: .cwd,
    permission_mode: "default"
  }
  + (if .toolCall then (tool | {tool_name: .name, tool_input: .input}) else {} end)
  + (if $event == "PostToolUse" then {tool_response: (.result // .error)} else {} end)
  + (if $event == "UserPromptSubmit" then {prompt: .lastUserInput} else {} end)
  + (if $event == "SessionStart" then {source: "startup"} else {} end)
' <<<"$input") || reply

if [ -n "$matcher" ]; then
  name=$(jq -r '.tool_name // ""' <<<"$claude")
  [[ $name =~ ^($matcher)$ ]] || reply
fi

export AI_HARNESS=antigravity
if [ "$async" = 1 ]; then
  (sh -c "$command" <<<"$claude" >/dev/null 2>&1 &)
  reply
fi

out=$(sh -c "$command" <<<"$claude") || reply
[ -n "$out" ] || reply
# Plain text from the session and prompt events counts as context, as in Claude Code.
jq -e 'type == "object"' >/dev/null 2>&1 <<<"$out" ||
  out=$(jq -n --arg text "$out" '{hookSpecificOutput: {additionalContext: $text}}')

reply "$(jq -c --arg event "$event" '
  .hookSpecificOutput.additionalContext as $context
  | if $event == "PreToolUse" then
      ({deny: "deny", allow: "auto_approve", ask: "ask"}[.hookSpecificOutput.permissionDecision // ""]) as $decision
      | if $decision then {decision: $decision, reason: .hookSpecificOutput.permissionDecisionReason} else {} end
    elif $event == "Stop" then
      if .decision == "block" then {decision: "continue", reason: .reason} else {} end
    elif $context or .continue == false then
      (if $context then {injectSteps: [{systemMessage: $context}]} else {} end)
      + (if .continue == false then {terminationBehavior: "terminate"} else {} end)
    else {}
    end
  | with_entries(select(.value != null))
' <<<"$out" 2>/dev/null)"
