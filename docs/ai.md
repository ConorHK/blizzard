# The ai module

`homeManager.ai` sets up the agent harnesses, pi and Claude Code, so that a
feature added once reaches both. `core` imports it, so every home has it.
A downstream flake sets the same options and gets the same features.

## Pieces

| Piece | Source | Role |
|---|---|---|
| Shared setup | [`shared.nix`](../modules/home/core/cli/ai/shared.nix), [`skills.nix`](../modules/home/core/cli/ai/skills.nix), [`ai.nix`](../modules/home/core/cli/ai/ai.nix) | `programs.ai`: rules, env, MCP servers and skills for every harness; this repo's own rules and defaults |
| pi | [`pi/`](../modules/home/core/cli/ai/pi/) | `programs.pi`: settings, extensions, rules, the jail. See [pi-extensions.md](pi-extensions.md) |
| Claude Code | [`claude/`](../modules/home/core/cli/ai/claude/) | `programs.claude`: settings, rules, commands, MCP servers |

pi is always on. Claude Code is on where `programs.claude.enable` is set.

## Shared setup

What every harness should have is set once, under `programs.ai`, and each
harness module renders it in its own format:

| Option | pi | Claude Code |
|---|---|---|
| `rules` | Joined into `~/.pi/agent/AGENTS.md` | One file each in `~/.claude/rules` |
| `skills` | `~/.agents/skills` | `~/.claude/skills` |
| `env` | Exported by the `pi` wrapper | `env` in `settings.json` |
| `mcpServers` | Merged into `~/.pi/agent/mcp-adapter.json` | Merged into `~/.claude.json` |

A rule, an env var or a server for one harness alone goes in that harness's
own option: `programs.pi.rules`, `programs.claude.rules`, `programs.pi.env`,
`programs.claude.settings.env`, `programs.pi.mcp.servers`,
`programs.claude.mcpServers`.

An MCP server is its `command`, `args` and `env`, plus three optional keys
that never reach the server's own config as written:

```nix
programs.ai.mcpServers.tickets = {
  command = "tickets-mcp";
  approve = [ "delete*" "put*" ];
  claude.args = [ "--read-only" ];
};
```

- `approve` lists tool-name globs the user must say yes to. pi gets them as
  the adapter's `approveTools`; Claude Code gets an ask rule per glob
  (`mcp__tickets__delete*`), which prompts in every permission mode.
  `approve = false` marks a server that only reads: pi never asks, and Claude
  Code gets an allow rule for the whole server.
- `pi` and `claude` hold fields for one harness. They win over the shared
  ones, so a server can start with other arguments in one harness.

## Claude Code

`programs.claude.settings` is `~/.claude/settings.json`. Any module may set
part of it, and the parts merge as options do:

- A scalar set outside replaces the module's default.
- A null removes a default, since a module cannot unset a key another one set.
- Lists join. A hook list or `permissions.allow` set in three modules holds
  all three, so a feature adds its own hooks and never rewrites the file.

```nix
programs.claude.settings = {
  model = "sonnet";
  effortLevel = null;
  hooks.Stop = [ { hooks = [ { type = "command"; command = "my-hook"; } ]; } ];
  permissions.allow = [ "Bash(my-hook:*)" ];
};
```

The module's own part gives every Claude Code home:

| Setting | Does |
|---|---|
| SessionStart hooks | Label the herdr-core terminal with the session; warn about other agents in the checkout |
| UserPromptSubmit hook | Name the Herdr tab after the first prompt |
| SessionEnd hook | Clear the canvas sidebar |
| WorktreeCreate, WorktreeRemove hooks | EnterWorktree makes a jj workspace under `~/.herdr/workspaces/<repo>/` in a jj repo, a git worktree elsewhere |
| Status line | Model, effort, context use, plan limits |
| `CLAUDE_CODE_PLUGIN_DIRS` | The sudo-ssh plugin |

The Herdr hooks call `herdr-*` commands and do nothing on a host without
them; see [herdr-agents.md](herdr-agents.md).

The other options:

- `rules`: the files in `~/.claude/rules`, which Claude Code reads at every
  start. The shared rules arrive here; set it for a file only Claude Code
  should read.
- `commands`: slash commands, as `~/.claude/commands/<name>.md`.
- `mcpServers`: merged by name into `~/.claude.json`, the only place Claude
  Code reads user-scope servers from. That file also holds its login and
  per-project state, so the module never owns it. The shared servers arrive
  here too.
- `package`: null where something else installs Claude Code.

Settings, rules and commands are copied, not linked. Claude Code rewrites
`settings.json`, and a copy replaces a file an earlier setup left behind,
where a link would stop the activation.

## Adding a feature

A feature that both harnesses can have is one command that does the work,
plus the thinnest adapter each harness needs: a hook entry in
`programs.claude.settings`, an extension in `programs.pi`. The ogham module
does this: it sets its Claude Code hooks itself when
`programs.ogham.claude.enable` is on, and the pi extension is its twin.
