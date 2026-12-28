# The ai module

`homeManager.ai` sets up the agent harnesses, pi and Claude Code, so that a
feature added once reaches both. `core` imports it, so every home has it.
A downstream flake sets the same options and gets the same features.

## Pieces

| Piece | Source | Role |
|---|---|---|
| Shared setup | [`shared/`](../modules/home/core/cli/ai/shared/), [`hooks/`](../modules/home/core/cli/ai/hooks/), [`skills.nix`](../modules/home/core/cli/ai/skills.nix), [`ai.nix`](../modules/home/core/cli/ai/ai.nix) | `programs.ai`: rules, env, MCP servers, hooks and skills for every harness; this repo's own rules and defaults |
| pi | [`pi/`](../modules/home/core/cli/ai/pi/) | `programs.pi`: settings, extensions, rules, the jail. See [pi-extensions.md](pi-extensions.md) |
| Claude Code | [`claude/`](../modules/home/core/cli/ai/claude/) | `programs.claude`: settings, rules, commands, MCP servers |
| Merge | [`mergeJson/`](../modules/lib/mergeJson/) | `flake.lib.mergeJson`: joins JSON fragments into one file |

pi is always on. Claude Code is on where `programs.claude.enable` is set.

## Native files, merged at build time

Nix only wires the files into place. Every setting, hook, MCP server and
rule is a file in its own format beside the module that adds it, and calls
programs by name. A module that adds to a file many modules share, such as
`~/.claude/settings.json`, puts its piece in a JSON fragment and adds the
path to a `...Fragments` option:

```nix
programs.claude.settingsFragments = [ ./settings.json ];
```

`flake.lib.mergeJson` joins the fragments in order with
[`merge.jq`](../modules/lib/mergeJson/merge.jq):

- Objects merge key by key.
- Lists join. A hook list or `permissions.allow` set in three fragments
  holds all three, so a feature adds its own hooks and never rewrites the file.
- A later scalar wins. A module's own defaults go first with `lib.mkBefore`,
  so any other fragment overrides them.
- A null removes a key an earlier fragment set.

Where one harness needs another shape, a `.jq` file beside the module turns
the merged shared file into it, so each piece is still written once.

The programs a hook or a setting calls are on the home's `PATH`
(`home.packages`), not written as store paths. Paths a harness must read sit
at a fixed place in home, written with `~/`, which each harness expands:
pi packages at `~/.pi/agent/packages/<name>`, the sudo-ssh plugin at
`~/.claude/sudo-ssh`. A value that only exists at build time, such as a
secret's path, reaches a file as an environment variable: zai's
`models.json` reads its key with `!cat "$ZAI_API_KEY_FILE"`, which the `pi`
wrapper sets.

## Shared setup

What every harness should have is set once, under `programs.ai`, and each
harness module renders it in its own format:

| Option | pi | Claude Code |
|---|---|---|
| `rules` | Joined into `~/.pi/agent/AGENTS.md` | One file each in `~/.claude/rules` |
| `skills` | `~/.pi/agent/skills` | `~/.claude/skills` |
| `env` | Set by a wrapper around `pi` | `env` in `settings.json` |
| `mcpServerFragments` | Merged into `~/.pi/agent/mcp-adapter.json` | Merged into `~/.claude.json` |
| `hookFragments` | Run by the `ai-hooks` extension | `hooks` in `settings.json` |

A rule, an env var or a server for one harness alone goes in that harness's
own option: `programs.pi.rules`, `programs.claude.rules`, `programs.pi.env`,
an `env` key in a `programs.claude.settingsFragments` file,
`programs.pi.mcpAdapterFragments`, `programs.claude.mcpServerFragments`.

An MCP server fragment holds servers by name, each its `command`, `args` and
`env`, plus keys that never reach the server's own config as written:

```json
{
  "tickets": {
    "command": "tickets-mcp",
    "approve": ["delete*", "put*"],
    "claude": { "args": ["--read-only"] }
  }
}
```

- `approve` lists tool-name globs the user must say yes to. pi gets them as
  the adapter's `approveTools`; Claude Code gets an ask rule per glob
  (`mcp__tickets__delete*`), which prompts in every permission mode.
  `"approve": false` marks a server that only reads: pi never asks, and
  Claude Code gets an allow rule for the whole server.
- `pi`, `claude` and `antigravity` hold fields for one harness. They win over
  the shared ones, so a server can start with other arguments in one harness.

[`mcp-pi.jq`](../modules/home/core/cli/ai/shared/mcp-pi.jq),
[`mcp-claude.jq`](../modules/home/core/cli/ai/shared/mcp-claude.jq) and
[`mcp-claude-permissions.jq`](../modules/home/core/cli/ai/shared/mcp-claude-permissions.jq)
do the rendering.

## Hooks

A hook is a command that runs at an event of a session. Both harnesses run
the same command, with Claude Code's hook protocol as the contract: the event
arrives as JSON on stdin, and the reply, if any, is JSON on stdout.

A hook fragment lists hooks by event:

```json
{
  "PreToolUse": [{ "matcher": "Bash|mcp__.*", "command": "my-guard" }]
}
```

```nix
programs.ai.hookFragments = [ ./hooks.json ];
home.packages = [ my-guard ];
```

| Event | Runs | pi event behind it |
|---|---|---|
| `SessionStart` | When a session starts, resumes or is cleared | `session_start`, except a reload |
| `UserPromptSubmit` | When the user sends a prompt | `input`, except what an extension sends |
| `PreToolUse` | Before a tool runs; may refuse the call | `tool_call` |
| `PostToolUse` | After a tool ran | `tool_result` |
| `Stop` | When the model is done and nothing was interrupted | `agent_settled` |
| `SessionEnd` | When the session ends | `session_shutdown`, except a reload |

Each entry has a `command` and four optional fields:

- `matcher`: a pattern the whole tool name must match, for the tool events.
  Names are Claude Code's. In pi, `bash` is `Bash`, and a call through
  pi-mcp-adapter is `mcp__<server>__<tool>`, so one matcher serves both.
- `interactive`: run only in a session a person sits at. A print run and a
  subagent borrow the terminal of whatever started them, so a hook that
  labels or draws on the terminal sets this.
- `async`: start the hook and do not wait for it.
- `timeout`: seconds before the hook is stopped.

[`check.jq`](../modules/home/core/cli/ai/hooks/check.jq) fails the build on
another event or field. [`claude.jq`](../modules/home/core/cli/ai/hooks/claude.jq)
renders the merged hooks for Claude Code.

What a hook can say back:

- `systemMessage`: shown to the user.
- `hookSpecificOutput.additionalContext`: given to the model. From the
  session and prompt events, plain text on stdout counts as this too. pi adds
  it as a hidden message when the next run starts.
- `hookSpecificOutput.permissionDecision = "deny"` from `PreToolUse`, with
  `permissionDecisionReason`: the call does not run and the model is told why.
- `continue = false` from `UserPromptSubmit`, with `stopReason`: the prompt
  joins the conversation but starts no run, and the user is shown the reason.
  The model reads the prompt when the next run starts.

A hook that fails, hangs or prints something else decides nothing, in both
harnesses. `AI_HARNESS` is `pi` or `claude`, for the rare hook that must
know. Every hook gets `permission_mode`; pi asks for no permission, so there
it is always `auto`.

[`pi-adapter.ts`](../modules/home/core/cli/ai/hooks/pi-adapter.ts) is the pi
side. It reads the hooks from `~/.pi/agent/ai-hooks.json` and registers a
handler only for the events that have one.

Events only Claude Code has (`WorktreeCreate`, `Notification`) go in a
`programs.claude.settingsFragments` file.

## Claude Code

`programs.claude.settingsFragments` is `~/.claude/settings.json`. A fragment
from outside overrides the module's own
[`settings.json`](../modules/home/core/cli/ai/claude/settings.json), and a
null removes one of its keys:

```json
{
  "model": "sonnet",
  "effortLevel": null,
  "hooks": { "Stop": [{ "hooks": [{ "type": "command", "command": "my-hook" }] }] },
  "permissions": { "allow": ["Bash(my-hook:*)"] }
}
```

The module's own part gives every Claude Code home:

| Setting | Does |
|---|---|
| WorktreeCreate, WorktreeRemove hooks | EnterWorktree makes a jj workspace under `~/.herdr/workspaces/<repo>/` in a jj repo, a git worktree elsewhere |
| Status line | Model, effort, context use, plan limits |
| `CLAUDE_CODE_PLUGIN_DIRS` | The sudo-ssh plugin |

The hooks it shares with pi arrive from `programs.ai.hookFragments`; the
Herdr ones are in [herdr-agents.md](herdr-agents.md).

The other options:

- `rules`: the files in `~/.claude/rules`, which Claude Code reads at every
  start. The shared rules arrive here; set it for a file only Claude Code
  should read.
- `commands`: slash commands, as `~/.claude/commands/<name>.md`.
- `mcpServerFragments`: files of servers by name, merged by name into
  `~/.claude.json`, the only place Claude Code reads user-scope servers from.
  That file also holds its login and per-project state, so the module never
  owns it. The shared servers arrive here too.
- `package`: null where something else installs Claude Code.

Settings, rules and commands are copied, not linked. Claude Code rewrites
`settings.json`, and a copy replaces a file an earlier setup left behind,
where a link would stop the activation.

## Adding a feature

A feature that fits the hook events is one entry in a
`programs.ai.hookFragments` file, and both harnesses have it. The Herdr glue,
[`herdr.json`](../modules/home/core/cli/ai/hooks/herdr.json), works this way.

A feature that needs more of one harness stays a pair: one command that does
the work, a hook entry in a `programs.claude.settingsFragments` file and an
extension in `programs.pi`. Ogham is a pair, since its pi side opens dialogs
and reads the session's branch, which a hook cannot.

## Antigravity

`programs.ai.antigravity.enable` installs the Antigravity CLI, `agy`, and
hands it the whole shared setup:

| Option | Antigravity |
|---|---|
| `rules` | One file each in `~/.gemini/config/rules`, marked `trigger: always_on` |
| `skills` | `~/.gemini/config/skills` |
| `env` | Set by a wrapper around `agy` |
| `mcpServerFragments` | Merged by name into `~/.gemini/config/mcp_config.json` |
| `hookFragments` | Merged as the `ai` entry into `~/.gemini/config/hooks.json` |

`agy` edits both JSON files itself (`agy mcp add`, hook toggles), so the
module merges into them and never owns them. It leaves `~/.gemini/GEMINI.md`
to `agy`.

Shared skills stay out of `~/.agents/skills`: every Agent Skills tool reads
that folder, Antigravity included, so a skill there could not be held back.

Each shared rule and skill has a switch, on unless set:

```nix
programs.ai.antigravity = {
  rules.adhd-output.enabled = false;
  skills.simple-english.enabled = false;
};
```

This repo turns those two off with `mkDefault`, so a home turns them back on
with a plain `true`.

### Hooks

Antigravity has its own hook protocol, with other event names, camelCase
JSON and its own tool names. [`antigravity-adapter.sh`](../modules/home/core/cli/ai/hooks/antigravity-adapter.sh), called by [`hooks.jq`](../modules/home/core/cli/ai/antigravity/hooks.jq),
runs each shared hook between the two, so the command still sees Claude
Code's protocol:

| Shared event | Antigravity event |
|---|---|
| `SessionStart` | `SessionStart` |
| `UserPromptSubmit` | `PreInvocation`, once per new prompt text |
| `PreToolUse`, `PostToolUse` | The same, for every tool; the adapter applies `matcher` |
| `Stop` | `Stop` |
| `SessionEnd` | None; Antigravity has no such event |

Tool names reach the hook as Claude Code's: `run_command` is `Bash`,
`read_file` is `Read`, `write_file` is `Write`, `edit_file` is `Edit`, and an
MCP call is `mcp__<server>__<tool>`. The native arguments stay in
`tool_input` beside the mapped ones.

What a hook says back:

- `permissionDecision` from `PreToolUse`: `deny` blocks with its reason,
  `allow` approves, `ask` asks.
- `additionalContext` from the session and prompt events: added as a system
  message. Antigravity has no channel for it after a tool runs.
- `continue = false` from `UserPromptSubmit`: ends the run.
- `decision = "block"` from `Stop`: keeps the agent going with the reason.
- `systemMessage`: dropped; Antigravity has nowhere to show it.

`interactive` hooks skip subagent conversations. `AI_HARNESS` is
`antigravity`.

### MCP approval

Antigravity asks before any MCP tool its permissions do not name, so an
`approve` list holds. `"approve": false` does not reach it: `agy` keeps its
permissions where the docs do not say.
