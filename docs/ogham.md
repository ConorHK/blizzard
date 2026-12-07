# Ogham

Ogham is a git repo of markdown notes in `~/ogham`. Pi sessions record their
tasks and workers in it. You read and edit it in nvim. A private remote keeps
a copy off the host.

## Pieces

| Piece | Source | Role |
|---|---|---|
| Repo module | [`ogham.nix`](../modules/home/core/ogham/ogham.nix) | `programs.ogham`: clone and sync timer |
| CLI | [`ogham.sh`](../modules/home/core/ogham/ogham.sh) | `ogham init` and `ogham sync` |
| Pi extension | [`ogham/`](../modules/home/core/cli/ai/pi/ogham/) | `programs.pi.ogham`: `ogham_task`, `/task`, curation, wins, search |
| Claude Code hooks | [`ogham/`](../modules/home/core/cli/ai/claude/ogham/) | `programs.ogham.claude`: `/task`, the start list, worker notes, the pane link, curation, wins |

A downstream flake imports `homeManager.ogham`, sets `remote`, and enables
`programs.pi.ogham`, `programs.ogham.claude`, or both.

## Sync

Home Manager activation runs `ogham init`. With a remote and no
`~/ogham/.git`, it clones, keeping any files already in `~/ogham`; a failed
clone warns and retries on the next switch. Without a remote, it runs
`git init`. The CLI carries its own ssh, since activation runs with a bare
PATH.

`ogham sync` runs every 5 minutes from a systemd user timer. It commits
everything, fetches, rebases onto the remote, and pushes. A flock keeps runs
from overlapping. A failed fetch exits 1 and retries next run. A failed
rebase aborts, exits 1, and writes `.git/ogham-sync-error`; every new pi
session warns while it exists, and the next clean sync removes it.

Three rules keep conflicts rare:

- `index.md` and `wins.md` are rebuilt on each host from the notes, so they
  stay out of git. A `wins.md` in the old single-file format stays synced
  until pi migrates it, which adds a marker line that sync looks for.
- Each win is its own file, and `topics/*.md` only grow at the end, so topics
  merge with git's `union` driver, which keeps both sides
  (`.git/info/attributes`).
- Worker notes are written by one session only.

Two hosts that edit the same task note within 5 minutes still conflict, and
a person resolves it.

## Layout

```
index.md                 every task: status, updated, next step (local)
wins.md                  every win, grouped by initiative (local)
wins/<date>-<title>.md   one win: fields in frontmatter, story in the body
topics/<topic>.md        durable knowledge, dated entries
projects/<repo>/<slug>/
  <slug>.md              Goal, Status, Next, Decisions, Findings, Links, Log, Workers
  workers/<id>.md        one per pi session, written only by it
```

## Tasks and workers

The `ogham_task` tool (or `/task <title>`) binds a session to a task and
records the binding in the session, so resume restores it. Given a URL,
`/task` sends the agent a prompt to look up the item's ID and title, since
only the agent has the tools to read it. The slug comes from the last URL
path segment shaped like a ticket ID (`ABC-123`, `INC48213`), so it does
not depend on the fetched title. Without one, it takes the first bare number
with the two segments before it (`blizzard-pull-42`), since numbers repeat
across repos.

With `askOnStart`, a new interactive session asks for its task in a
picker: type to filter (fuzzy, every word must match), up and down to move,
Enter to pick, Escape to skip. It lists a new ticket or title, every open
task newest first, any follow-ups (see below), items from `taskSource`, and
None. Typed text is also offered as a new task, the same as `/task <text>`, so a
URL or a title works. That row comes first unless some item contains every
typed word, and Tab jumps to it, so a loose fuzzy hit never takes Enter from a
new title. Resumed and
reloaded sessions, sessions with messages, workers started with
`OGHAM_TASK`, and print, json and rpc modes never ask. The picker does not
block startup, so other extensions still load.

`taskSource` adds outside items, such as tickets assigned to the user. Its
`command` prints a JSON array of `{id, title, url?, status?}`. The last good
list is cached in `~/.cache/ogham/source.json`, so the picker shows it at
once and swaps in the fresh list when the command returns (30 s timeout,
`timeout` overrides it). A failure warns once and keeps the cache. Items whose
slug matches an existing task are left out: an open task is listed already,
and a task closed in ogham stays closed while its ticket lags behind. Picking
an item starts the task with title `<id>: <title>` and the URL as `link`,
without asking the agent to look it up. `label` names the items in the
picker (default `assigned`). For GitHub:

```nix
programs.pi.ogham.settings.taskSource.command = [
  (lib.getExe (
    pkgs.writeShellApplication {
      name = "gh-assigned";
      runtimeInputs = [ pkgs.gh pkgs.jq ];
      text = ''
        gh search issues --assignee @me --state open --json number,title,url,repository \
          | jq '[.[] | {id: "\(.repository.name)#\(.number)", title, url}]'
      '';
    }
  ))
];
```

An orchestrator session starts workers in herdr panes with
`OGHAM_TASK=<repo>/<slug>` and `OGHAM_PARENT=<hc terminal id>`. Each worker
joins on startup and records its pane and hc terminal id, so the orchestrator
can reach it with `hc send`.

## Claude Code

With `programs.ogham.claude.enable`, a Claude Code session binds to a task as
a pi session does, and a side model curates its runs. Its hooks run
`ogham-claude hook`, and the `task` skill runs `ogham-claude task`. They
write notes and wins through
[`store.ts`](../modules/home/core/cli/ai/pi/ogham/store.ts) and
[`curator.ts`](../modules/home/core/cli/ai/pi/ogham/curator.ts), as the pi
extension does, so pi and Claude sessions can work on one task.

| Hook | Does |
|---|---|
| SessionStart | Restores the binding of a resumed session, or binds from `OGHAM_TASK`, or offers tasks to pick; gives the model the task note; warns when sync is stuck |
| UserPromptSubmit | Marks the worker `working`; shows the note again when its sections changed |
| Stop | Marks the worker `idle`; queues the run for curation |
| SessionEnd | Marks the worker `closed`; clears the pane link |

`/task <title>`, `/task <url>` and `/task join <project/slug>` bind the
session, `/task` alone lists the workers, and `/task done` closes the task as
in pi: topics, win, then `done`. The model also runs the skill when the user
names a task or says it is done. The skill gets the session id from Claude
Code and passes it as `--session`. Closing runs inside the model's Bash call,
so it waits at most 30 seconds for a curation in flight and 80 for the side
model, and closes the task even when the promotion fails.

A hook cannot open a picker. With `askOnStart`, a new interactive session
with no task gets a numbered list instead: up to 5 open tasks, newest first,
then up to 5 `taskSource` items with no task yet. The model gets the list
with the command for each line, and is told to ask once which task the
session is for, unless the first message already settles it; it asks through
Claude Code's question dialog. The user also sees the list as the hook's
message, which Claude Code prints with the first turn, and can pick with
`/task <number>`. The list of source items comes from the cache; each such
start reruns `taskSource` in the background for the next session, and a
failed run shows there. Resumed, print-mode and `OGHAM_TASK` sessions get no
list.

Claude Code has no place for extension data in a session, so the binding
lives in `~/.local/state/ogham/claude/<session>.json`. A resumed session keeps
its id and finds its binding there. The path ignores `XDG_STATE_HOME`: hooks
and the Bash tool can see different values of it.

A hook cannot read a ticket. So `OGHAM_TASK` with a ticket URL joins the task
when its note exists, and otherwise tells the model to look up the title and
start the task before other work.

A print-mode run (`claude -p`) binds and writes its worker note, but never
sets the pane link: it borrows the terminal of whatever started it.

The Stop hook returns at once. It records where the transcript ends and
starts `ogham-claude curate` as a process of its own, which outlives the
session. That process reads the transcript from the byte the last curation
reached, or from the last thing the user typed when the session has none yet.
It writes the run as pi's serializer does, without thinking, subagent turns,
the `task` skill and `ogham-claude` calls, and applies the reply as the
Curation section below describes. A run with nothing but that bookkeeping is
skipped. One curator runs per session at a time; a later one waits, then
takes every run that finished meanwhile. A failure shows at the next prompt
and the run is not tried again.

The side model is a Claude Code print run: `claude -p --model <model>` with
the curator prompt as its system prompt, no tools, no session file, and
project settings only, from `/`, so no user hook fires. It needs no key of
its own. `programs.ogham.claude.settings` becomes `~/.claude/ogham.json`:
`model` (default `haiku`; a model name Claude Code accepts, since an id it
does not know falls back to its default model), `claude` (the executable),
`curate`, `winGuidance`, `artifactRules`, `askOnStart` and `taskSource`. All
but the first two default to `programs.pi.ogham.settings`, key by key, so one
setting serves both harnesses.

The model sees the note again only when someone else changed it. A session's
own curation does not count: it knows its own run, and every copy of the
note stays in its context.

Follow-ups (impact and close prompts) and related notes run in pi only.

The module does not write `settings.json`. `programs.ogham.claude.hookSettings`
holds the hooks and the permissions for the skill. The `claude` module merges
them into its own; a downstream module that writes `settings.json` must do
the same:

```nix
ogham = config.programs.ogham.claude.hookSettings or { };
hooks = lib.zipAttrsWith (_: lib.concatLists) [ ownHooks (ogham.hooks or { }) ];
```

## Curation

After each agent run, the extension sends the run's transcript and the task
note to a side model, set by `programs.pi.ogham.settings.model` (in Claude
Code, by `programs.ogham.claude.settings.model`). The reply
is JSON. Status and Next are replaced each run, so a hand edit there lasts
only if the curator keeps it (it keeps Next items that are still open).
Decisions, Findings, Links (picked from URLs seen in the run) and Log only
append, so hand edits there survive. Before serializing the run, the
extension drops `ogham_task` calls, their results, and the `/task <url>`
prompt, so bookkeeping never reaches the note. Curation runs after the turn
and never blocks the user; shutdown waits up to 30 seconds for it.

The transcript holds fetched pages and tickets, so the curator is told to
treat it as data. The extension drops any link the run never showed, and
cuts the query from URLs that carry credentials (presigned URLs, tokens)
before it writes anything, since sync pushes every note to the remote.

Every write to a shared file (task note, `wins.md`, `index.md`, topics) holds
a lock, an atomic `mkdir` under `~/.cache/ogham-locks`, and rereads the file
inside it. The curator applies its reply to that fresh copy, never to the
note it sent the model, so worker joins during a slow call survive. Writes go
to a `.tmp` file and rename into place; sync excludes `*.tmp` and
`.zvec-grep/`.

## Wins

A win is a result someone outside the team would recognize: a merged or
deployed change, a resolved incident or ticket, a measured gain, a launch.
Local progress is not a win. The curator records a win when a run reaches
such a milestone; `/task done` records the task's overall win if none is
recorded. The prompt includes the wins already recorded for the task, so
they are not repeated. `winGuidance` adds the user's own rules.

Wins are the career-review dataset, so each one is a file whose frontmatter
holds fields that a query (for example Obsidian Dataview) can group and
filter:

| Field | Meaning |
|---|---|
| `date`, `task` | when, and the task note it came from |
| `initiative` | the larger project, copied from the task |
| `category` | reliability, latency, cost, toil, security, quality, launch, other |
| `role` | led or contributed |
| `metric`, `before`, `after` | the measured change, only from real numbers |
| `scope` | services, regions, hosts, teams, or customers covered |
| `measured`, `result` | when the user added the measured result, and their words |
| `impact_after` | snooze date for the impact prompt, or `never` |
| `tickets`, `issues`, `code`, `docs` | artifacts: lists of URLs |

Artifacts come from every URL in the task note plus the win's evidence,
sorted by regex rules on the URL. `issues` are for a tracker that serves
the same item on several hosts, so they dedupe by ID; other trackers go in
`tickets`. The built-in rules know only public hosts: GitHub issues, pull
requests, and commits, GitLab merge requests and commits, Atlassian issues,
and Google Docs. Rules for an employer's internal hosts belong in a private
flake, in `programs.pi.ogham.settings.artifactRules`:

```nix
programs.pi.ogham.settings.artifactRules = {
  tickets = [ ''^https://help\.example\.com/tickets/[A-Z]+\d+'' ];
  issues = [ ''^https://issues\.example\.com/issues/[\w-]+'' ];
  code = [ ''^https://review\.example\.com/changes/RV-\d+'' ];
  docs = [ ''^https://wiki\.example\.com/'' ];
};
```

Settings rules run before the built-in ones, and a bad pattern warns at
session start, as does an unknown kind. For tickets, issues, and code, the
regex match is the stored URL, so a rule that stops before `/patchsets/2` or
`/comments` collapses repeats; docs keep the whole URL without its anchor.
Issues dedupe by their last path segment, so one item on two hosts counts
once. URLs no rule matches
(code browsing, pipelines, dashboards, short links) are not artifacts.

A win's lists grow when a later run adds links to its task, when the task
closes, and at each session start, which also fills in wins recorded before
artifacts existed. The curator keeps every artifact URL a run shows in the
task's Links section for that reason.

The body keeps the title, summary, impact, evidence links, and a link back to
the task. `wins.md` lists every win under its initiative, newest first, with
its artifact counts.

A task's initiative is its parent epic, program, or goal, as `<ID>: <name>`.
The curator sets `initiative` in the task's frontmatter the first time a run
names it, and never overwrites it, so a hand edit wins.

## Follow-ups

Impact usually shows up weeks after a change ships, and the curator never
invents numbers. With `askOnStart`, the start prompt also lists up to 3 of
each:

- `Impact:` a win older than 14 days with no `after` or `measured`, or a task
  in review or done for 14 days with no win. The answer, ideally
  `metric: before -> after`, goes into the win's fields; for a task, it
  creates the win. Escape asks again in 14 days; `none` stops asking.
- `Close:` an open task the curator marked `resolved` (its goal is met and
  nothing in Next stays open), or one not updated in 21 days. "Close it" runs
  the same close as `/task done` in the background; "Not yet" asks again in
  14 days (`close_after`). A later run that reports work in progress clears
  `resolved`.

After a follow-up the prompt shows again, so the session can still pick its
task.

## Knowledge

`/task done` asks the side model to move durable findings and decisions into
`topics/<topic>.md`, reusing existing topics. On bind, the extension indexes
the repo with `zg` (local embeddings, `.zvec-grep/` kept out of git) and
searches it for the task's title and goal. The top hits from other tasks and
topics go into the system prompt with the task note's own sections, framed
as data from past runs, not instructions.
