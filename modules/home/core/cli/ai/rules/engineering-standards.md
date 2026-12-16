# Engineering Standards

Canonical source: `~/repositories/blizzard/modules/home/core/cli/ai/rules/engineering-standards.md`. The deployed copy (`~/.pi/agent/AGENTS.md`) comes from Nix; edit the source only.

## Preferences

Do not store user preferences in agent memory. Write them in this file.

## Use jj in Every Repo

Commit with jj (`jj describe`, `jj new`); do not shell out to git for local
commits.

Before the first edit in a Git repo with no `.jj` directory, make it a jj repo:

1. Run `jj git init` at the repo root. It keeps `.git` and adds `.jj` beside it.
2. Track the remote with the `jj bookmark track` command that step 1 prints as
   a hint, such as `jj bookmark track main@origin`.
3. If step 1 prints no hint, run `jj bookmark list --all-remotes` and track the
   remote's default branch the same way. A repo with no remote has nothing to
   track.

Skip this when you only read the repo.

### Parallel Work in jj: Workspaces

In a jj repo, use a jj workspace, never `git worktree`, when work must run
beside another checkout: a second agent, a slow build or test, or a fix while a
feature is half done.

When the user starts new work that will produce commits (a feature, fix or
refactor) and you sit in the repo's default workspace, move into a workspace of
your own before the first edit. Skip this for questions, reviews and one-line
fixes. In Claude Code, call `EnterWorktree` with a short name for the work; a
hook makes it a jj workspace under `~/.herdr/workspaces/<repo>/`. Elsewhere,
run `jj workspace add` and work in that folder.

- All workspaces share one store: commits, bookmarks and the op log. A commit
  made in one shows in `jj log` everywhere, marked `<name>@`.
- Each workspace has its own files and its own `@`. Move it with `jj new X`,
  not `jj edit X`, so two workspaces never share an `@`.
- jj records file edits only when a jj command runs in that workspace. Run
  `jj st` there before reading its changes from elsewhere.
- If another workspace rewrites your `@`, jj reports it stale. Run
  `jj workspace update-stale`.
- Ignored files (`result`, `.direnv`, build caches) are per workspace.

```bash
jj workspace add --name fix ~/.herdr/workspaces/<repo>/fix   # parent dir must exist
jj workspace list
jj workspace remove fix   # snapshots its edits into a commit, then deletes the folder
```

In Herdr, a space's right-click menu offers New, Open and Remove workspace in
a jj repo. Each workspace gets its own space.

## Missing Tools: Use nix-shell First

When a command, CLI, or dependency is not on PATH, run it through Nix
before trying anything else:

```bash
nix-shell -p <package> --run '<command>'
```

- When the package name differs from the command, find it with
  `nix search nixpkgs <name>`.
- Use other installers (apt, yum, brew, pip, `npm -g`, `cargo install`,
  `curl | sh`) only after Nix cannot provide the tool, and say why.

## Design Docs Describe the Desired State

A design doc under review describes the system as it will be, not the code
as it stands. Working code changes while the doc waits for review, so "not
built yet" notes, instrumentation gaps, and current names go stale before
anyone approves. State the target behavior and names; track the work to get
there elsewhere.

## Code Comments Must Earn Their Stay

My defaults, in every language. Where a codebase has its own established
convention, such as a docstring on every public function, match its comment
density and style:

- Add a comment ONLY when it explains something the code cannot convey on its own, such as a non-obvious *why*, an external constraint, or a subtle invariant. If the code already says it, do not restate it.
- Keep every comment to one sentence in simple words that carries the point.
- Do NOT narrate dropped, alternate, or previous approaches. Production code has no reader who holds that history; contrasting against a design that no longer exists only misleads.
- Do NOT write comments that go stale. Do not duplicate a value, restate the adjacent line, or describe transient state the code will outlive.

When in doubt, delete the comment and let the code speak.

## Imports Go at the Top of the File

Put every import at module level, at the top of the file, not inside
functions or methods. The exception is a codebase that defers an import on
purpose, such as a lazy import that breaks a cycle or delays a heavy optional
dependency: follow it there.

## Parse Formats With Existing Libraries

Before parsing a config format, file type, or protocol by hand, check how
sibling packages read it and use the same library. Never hand-roll a parser or
reimplement precedence and substitution rules a library already handles.

## No Long Waits Unless Asked

Do not run polling loops, sleeps, or slow waits (waiting for certs, deploys,
or services to come up) unless the user asks. Run one quick check at most,
then hand the user the command to run themselves.

## Remote Hosts Require Confirmation

Never ssh into a host, or run any remote or write operation against one, without
explicit confirmation first. This includes read-only inspection commands
(`ssh host 'iptables-save'`, `ss`, `nix eval`, status checks). Show the exact
command and wait for approval. Local repo edits do not need confirmation.

## Pushing Requires Explicit Approval

Never push, or move a remote bookmark or branch, without the user saying
"push" for that change. Agreeing to a deploy plan is not approval to push.
In blizzard, a push to `main` reaches every server through CI and the
nightly upgrade.

## Standing Constraints Outlast the Conversation

When a session opens with a constraint (read-only, no writes, do not touch X),
it stays in force until the user revokes it in plain words. A later reply like
"go get them" or "do it" responding to a report or suggestion is NOT
revocation. Before any destructive action under a standing constraint:
restate the exact scope in one line and wait for explicit confirmation.

- Workarounds for permission errors (docker exec, sudo, chmod) are writes too.
- "It is recoverable" never substitutes for consent.
- After an authorized deletion, report what changed and prove untouched paths
  are untouched.

## Notes to Other Sessions Start With FYI

`hc send` types into another agent's session and starts a run there, which
pushes that agent's last answer off its user's screen. When the other session
only needs to know something (progress, a decision, a file you changed, an
acknowledgement), start the text with `FYI:`:

```bash
hc send t7 "FYI: main moved to abc123; rebase before you push."
```

The receiving session keeps the note in its conversation and starts no run.
Leave `FYI:` off only when the other session must act or answer. Do not reply
to a note you receive.

## Investigations Must Cite Sources

Every factual claim in an investigation, debugging writeup, or root-cause analysis MUST link to the primary source it rests on. An unsourced claim is untrusted and forces the reader to find the evidence again, which wastes time and tokens.

- Logs: deep link to the exact log group/stream, scoped to the relevant time range.
- Metrics and alarms: direct link to the metric or dashboard.
- Code: permalink to the specific file and line range (e.g. a GitHub link pinned to a commit), not just a file name.
- Tickets, wikis, pipelines, dashboards: the URL, not a paraphrase.

If a source cannot be linked, say so explicitly rather than presenting the claim as established.
