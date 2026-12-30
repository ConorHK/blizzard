# Herdr agent glue

Claude Code and pi get the same Herdr features. Each feature is one hook in
`programs.ai.hookFragments`, which both harnesses run; see [ai.md](ai.md). The hook
reads the event and calls a command from the herdr home module.

```
Claude Code settings  --+
                        +--> ai-* hook --> herdr-* command or hc --> hc, herdr-app, canvas file
pi's ai-hooks adapter --+
```

| Hook | Event | Does |
|---|---|---|
| `ai-session-label` | SessionStart | Labels the herdr-core terminal with the session (`pi.session`, `claude.session`, `antigravity.session`), so `herdr-resume` can reopen it |
| `ai-workspace-guard` | SessionStart | Runs `herdr-workspace-guard <folder>`: tells the user and the model about other live agents in the same jj workspace or git worktree |
| `ai-hc-note` | UserPromptSubmit | Keeps a note another agent sent with `hc send` (text that starts with `FYI:`) in the conversation without starting a run |
| `ai-tab-name` | UserPromptSubmit | Runs `herdr-tab-name <session> <prompt>`: names a default-named tab after the first prompt, once per session |
| `ai-canvas-clear` | SessionEnd | Runs `herdr-show --clear`: empties the canvas sidebar |

The hooks live in [`hooks/`](../modules/home/core/cli/ai/hooks/), listed in
[`herdr.json`](../modules/home/core/cli/ai/hooks/herdr.json), the
commands in [`agent-hooks/`](../modules/home/desktop/herdr/agent-hooks/) and
[`herdr-show/`](../modules/home/desktop/herdr/herdr-show/). A hook does
nothing outside a Herdr terminal (`HC_TERMINAL_ID` unset) or on a host
without its command.

Drawing a page is not a hook: pi has the `show_ui` tool and Claude Code the
`herdr-show` skill, and both pipe the page to `herdr-show`.

## Rules the commands keep

- Subagents and print runs inherit `HC_TERMINAL_ID` but own no terminal. The
  five hooks are `interactive`, so they run only in a session a person sits at.
- `ai-hc-note` stops a prompt only when hc tagged it as another agent's
  (`<hc from="t7 name">`) and its text starts with `FYI:`. The note shows in
  the chat and the model reads it at the next run, so the last answer stays
  the last thing on screen. A note that lands during a run restarts nothing:
  pi adds it to that run after the current step, Claude Code after the run.
  The shared rules tell agents to mark such messages.
- `herdr-tab-name` names a tab only while it has a default name: its number,
  "Claude Code", or pi's title. A name the user set stays. The label
  `herdr.named=<session>` on the terminal stops a second run.
- The namer runs `claude -p --model haiku` detached, without `HC_TERMINAL_ID`
  and with project settings only, so its own hooks stay quiet.
- `herdr-show` writes `$XDG_STATE_HOME/pi-ui/<terminal>.json` and sets the
  terminal's `pi.ui` label, which the canvas mod watches.

## Claude only

The status line (`claude/statusline.sh`) reads plan limits that only Claude
Code passes to its status line. pi's own footer shows model and context use.
