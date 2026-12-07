import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import * as path from "node:path";
import { test } from "node:test";

const cli = process.env.OGHAM_CLAUDE ?? "ogham-claude";
const { lastPromptOffset, parseEntries, serializeRun } = await import(
	path.resolve(path.dirname(cli), "../lib/claude/ogham/transcript.ts")
);
const A = "aaaa1111-0000-4000-8000-000000000000";
const B = "bbbb2222-0000-4000-8000-000000000000";
const LINK = "https://example.com/issues/ACME-42";
const NOTE = "projects/repo/acme-42/acme-42.md";
const CLEARED = "label t9 ogham.link= ogham.title=";
const LABELLED = `label t9 ogham.link=${LINK} ogham.title=ACME-42: Fix the sync`;

// Transcript lines as Claude Code writes them.
const line = (entry: object) => `${JSON.stringify(entry)}\n`;
const user = (content: unknown, more: object = {}) => line({ type: "user", message: { role: "user", content }, ...more });
const assistant = (block: object, more: object = {}) =>
	line({ type: "assistant", message: { role: "assistant", content: [block] }, ...more });
const text = (value: string) => ({ type: "text", text: value });
const call = (id: string, name: string, input: object) => ({ type: "tool_use", id, name, input });
const result = (id: string, content: unknown) => user([{ type: "tool_result", tool_use_id: id, content }]);
const slash = (name: string, args: string) =>
	user(`<command-message>${name}</command-message>\n<command-name>/${name}</command-name>\n<command-args>${args}</command-args>`);
const bookkeeping = (session: string) =>
	[
		assistant(call("s1", "Skill", { skill: "task", args: "ACME-42" })),
		result("s1", "Launching skill: task"),
		user([text("Base directory for this skill: /repo/.claude/skills/task")], { isMeta: true }),
		assistant(call("b1", "Bash", { command: `ogham-claude task --session ${session} --title "ACME-42: Fix the sync"` })),
		result("b1", 'This session works on the ogham task "ACME-42: Fix the sync" (repo/acme-42) as worker.'),
	].join("");
const CURATION = {
	status: "Patch is in review.",
	next: ["merge it"],
	decisions: [],
	findings: ["sync lives in ogham.sh"],
	links: [],
	log: "fixed the sync",
	state: "review",
	initiative: "",
	win: {
		title: "Sync fixed",
		summary: "No more overlaps",
		impact: "Notes stay in sync",
		evidence: ["https://example.com/issues/ACME-42"],
		category: "reliability",
		role: "led",
	},
};

/** A vault, a repo, a fake hc that logs its arguments, and a fake claude that logs its call and prints a canned reply. */
function world() {
	const root = realpathSync(mkdtempSync(path.join(tmpdir(), "ogham-claude-")));
	const vault = path.join(root, "vault");
	const repo = path.join(root, "repo");
	const calls = path.join(root, "hc.log");
	mkdirSync(vault);
	mkdirSync(path.join(repo, ".git"), { recursive: true });
	mkdirSync(path.join(root, "bin"));
	writeFileSync(path.join(root, "bin", "hc"), `#!/bin/sh\necho "$*" >> ${calls}\n`, { mode: 0o755 });
	const side = path.join(root, "claude");
	const fake = [
		"#!/bin/sh",
		`n=$(($(cat ${side}.count 2>/dev/null || echo 0) + 1)); echo $n > ${side}.count`,
		`printf '%s\\0' "$@" > ${side}.args.$n; cat > ${side}.stdin.$n`,
		`env | grep -E '^(OGHAM_TASK|OGHAM_PARENT|HC_TERMINAL_ID|HERDR_PANE_ID)=' > ${side}.env.$n`,
		`cat ${side}.reply; exit $(cat ${side}.exit 2>/dev/null || echo 0)`,
	];
	writeFileSync(path.join(root, "bin", "claude"), `${fake.join("\n")}\n`, { mode: 0o755 });
	const transcript = path.join(root, "transcript.jsonl");
	const tickets = path.join(root, "tickets");
	writeFileSync(path.join(root, "bin", "tickets"), `#!/bin/sh\ncat ${tickets}.json\n[ ! -f ${tickets}.err ] || { cat ${tickets}.err >&2; exit 1; }\n`, { mode: 0o755 });
	const cache = path.join(root, "home/.cache/ogham/source.json");
	const base = {
		HOME: path.join(root, "home"),
		PATH: `${path.join(root, "bin")}:${process.env.PATH}`,
		OGHAM_VAULT: vault,
		HC_TERMINAL_ID: "t9",
		HERDR_PANE_ID: "w1:p2",
	};
	const run = (args: string[], input = "", env: Record<string, string> = {}) =>
		spawnSync(cli, args, { input, cwd: repo, env: { ...base, ...env }, encoding: "utf8" });
	const hookRaw = (event: string, session: string, more: object = {}, env: Record<string, string> = {}) =>
		run(["hook"], JSON.stringify({ hook_event_name: event, session_id: session, cwd: repo, ...more }), env);
	/** The hook's JSON reply, or undefined when it printed nothing. */
	const hook = (event: string, session: string, more: object = {}, env: Record<string, string> = {}) => {
		const result = hookRaw(event, session, more, env);
		assert.equal(result.status, 0, result.stderr);
		return result.stdout ? JSON.parse(result.stdout) : undefined;
	};
	const task = (session: string, ...args: string[]) => {
		const result = run(["task", "--session", session, ...args]);
		assert.equal(result.status, 0, result.stderr);
		return result.stdout;
	};
	const start = (session: string) => task(session, "--title", "ACME-42: Fix the sync", "--link", LINK, "--goal", "Sync stops failing");
	const read = (file: string) => readFileSync(path.join(vault, file), "utf8");
	const worker = (session: string, dir = "projects/repo/acme-42") => {
		const text = read(`${dir}/workers/${session.slice(0, 8)}.md`);
		return Object.fromEntries([...text.matchAll(/^([\w-]+): (.*)$/gm)].map((pair) => [pair[1], pair[2]]));
	};
	const hc = () => (existsSync(calls) ? readFileSync(calls, "utf8").trim().split("\n") : []);
	/** What the fake claude prints: a reply as `claude -p --output-format json` gives it. */
	const reply = (value: unknown, more: object = {}) =>
		writeFileSync(`${side}.reply`, JSON.stringify({ is_error: false, result: typeof value === "string" ? value : JSON.stringify(value), ...more }));
	const asked = () => (existsSync(`${side}.count`) ? Number(readFileSync(`${side}.count`, "utf8")) : 0);
	const ask = (n: number) => ({
		args: readFileSync(`${side}.args.${n}`, "utf8").split("\0").slice(0, -1),
		input: readFileSync(`${side}.stdin.${n}`, "utf8"),
		env: readFileSync(`${side}.env.${n}`, "utf8"),
	});
	const say = (...lines: string[]) => writeFileSync(transcript, lines.join(""), { flag: "a" });
	/** Ends a run as Claude Code does, then waits for its curation: a second curator queues behind the one the hook started. */
	const stop = (session: string, last: string, env: Record<string, string> = {}) => {
		hook("Stop", session, { transcript_path: transcript, last_assistant_message: last }, env);
		const done = run(["curate", "--session", session], "", env);
		assert.equal(done.status, 0, done.stderr);
	};
	const state = (session: string) => JSON.parse(readFileSync(path.join(root, "home/.local/state/ogham/claude", `${session}.json`), "utf8"));
	const configure = (settings: object) => {
		mkdirSync(path.join(root, "home/.claude"), { recursive: true });
		writeFileSync(path.join(root, "home/.claude/ogham.json"), JSON.stringify(settings));
	};
	const context = (reply: { hookSpecificOutput?: { additionalContext?: string } } | undefined) =>
		reply?.hookSpecificOutput?.additionalContext ?? "";
	/** What the tickets command prints, and what the last run of it left for new sessions. */
	const assign = (items: object[], cached = true) => {
		writeFileSync(`${tickets}.json`, JSON.stringify(items));
		mkdirSync(path.dirname(cache), { recursive: true });
		if (cached) writeFileSync(cache, JSON.stringify(items));
	};
	return { root, vault, repo, transcript, tickets, cache, run, hookRaw, hook, task, start, read, worker, hc, context, reply, asked, ask, say, stop, state, configure, assign };
}

test("a session with no task says nothing and clears the pane link", () => {
	const w = world();
	assert.equal(w.hook("SessionStart", A, { source: "startup" }), undefined);
	assert.equal(w.hook("UserPromptSubmit", A), undefined);
	assert.equal(w.hook("Stop", A), undefined);
	assert.equal(w.hook("SessionEnd", A), undefined);
	assert.deepEqual(w.hc(), [CLEARED]);
	assert.deepEqual(readdirSync(w.vault), []);
	assert.equal(existsSync(path.join(w.root, "home", ".local", "state")), false);
	assert.equal(w.task(A), "No ogham task bound.\n");
});

test("starting a task writes the notes, the index and the pane link", () => {
	const w = world();
	const output = w.start(A);
	assert.match(output, /^This session works on the ogham task "ACME-42: Fix the sync" \(repo\/acme-42\) as worker\.$/m);
	assert.match(
		output,
		new RegExp(`^Task note: ${path.join(w.vault, NOTE)}\\. A side model updates it after each run; edit it only when the user asks\\.$`, "m"),
	);
	assert.match(output, /^Workers join with OGHAM_TASK=repo\/acme-42 OGHAM_PARENT=t9 in their environment\.$/m);
	assert.match(output, /<task_note>\n## Goal\nSync stops failing\n<\/task_note>\n$/);

	const note = w.read(NOTE);
	assert.match(note, /^link: "https:\/\/example\.com\/issues\/ACME-42"$/m);
	assert.match(note, /## Workers\n\n- \[aaaa1111\]\(workers\/aaaa1111\.md\) worker, pane w1:p2\n$/);
	const fields = w.worker(A);
	assert.deepEqual(
		[fields.session, fields.status, fields.terminal, fields.pane, fields.cwd, fields.role],
		[A, "idle", "t9", '"w1:p2"', JSON.stringify(w.repo), "worker"],
	);
	assert.match(w.read("index.md"), /ACME-42: Fix the sync/);
	assert.deepEqual(w.hc(), [LABELLED]);
	assert.equal(w.task(A), `Task repo/acme-42: ACME-42: Fix the sync (worker).\nWorkers:\n- aaaa1111 worker idle pane w1:p2 terminal t9 updated ${fields.updated}\n`);
});

test("hooks keep the worker status, and the end clears the pane link", () => {
	const w = world();
	w.start(A);
	assert.equal(w.hook("UserPromptSubmit", A), undefined);
	assert.equal(w.worker(A).status, "working");
	assert.equal(w.hook("Stop", A), undefined);
	assert.equal(w.worker(A).status, "idle");
	assert.equal(w.hook("SessionEnd", A, { reason: "other" }), undefined);
	assert.equal(w.worker(A).status, "closed");
	assert.deepEqual(w.hc(), [LABELLED, CLEARED]);
});

test("a resumed session gets its task back", () => {
	const w = world();
	w.start(A);
	w.hook("SessionEnd", A);
	const reply = w.hook("SessionStart", A, { source: "resume" });
	assert.equal(reply.systemMessage, "ogham task: repo/acme-42");
	assert.equal(reply.hookSpecificOutput.hookEventName, "SessionStart");
	assert.match(w.context(reply), /works on the ogham task "ACME-42: Fix the sync" \(repo\/acme-42\) as worker/);
	assert.match(w.context(reply), /<task_note>\n## Goal\nSync stops failing\n<\/task_note>$/);
	assert.equal(w.worker(A).status, "idle");
	assert.equal(w.read(NOTE).match(/\[aaaa1111\]/g)?.length, 1);
	assert.deepEqual(w.hc(), [LABELLED, CLEARED, LABELLED]);
});

test("a changed note is shown once, at the next prompt", () => {
	const w = world();
	w.start(A);
	assert.equal(w.hook("UserPromptSubmit", A), undefined);
	const file = path.join(w.vault, NOTE);
	writeFileSync(file, readFileSync(file, "utf8").replace("## Status\n", "## Status\n\nPatch is in review\n"));
	const reply = w.hook("UserPromptSubmit", A);
	assert.match(w.context(reply), /^The ogham task note changed since you last read it\.\nThis session works on/);
	assert.match(w.context(reply), /## Status\nPatch is in review\n<\/task_note>$/);
	assert.equal(w.hook("UserPromptSubmit", A), undefined);
	// The log and the workers list are not shown, so they do not count as a change.
	writeFileSync(file, `${readFileSync(file, "utf8")}- another worker\n`);
	assert.equal(w.hook("UserPromptSubmit", A), undefined);
});

test("compaction shows the note again and keeps the worker status", () => {
	const w = world();
	w.start(A);
	w.hook("UserPromptSubmit", A);
	const reply = w.hook("SessionStart", A, { source: "compact" });
	assert.match(w.context(reply), /<task_note>/);
	assert.equal(w.worker(A).status, "working");
});

test("OGHAM_TASK joins a task as a worker of its parent", () => {
	const w = world();
	w.start(A);
	const env = { OGHAM_TASK: "repo/acme-42", OGHAM_PARENT: "t9", HC_TERMINAL_ID: "t12", HERDR_PANE_ID: "w1:p3" };
	const reply = w.hook("SessionStart", B, { source: "startup" }, env);
	assert.equal(reply.systemMessage, "ogham task: repo/acme-42");
	assert.match(w.context(reply), /"ACME-42: Fix the sync" \(repo\/acme-42\) as worker/);
	assert.deepEqual([w.worker(B).parent, w.worker(B).terminal], ["t9", "t12"]);
	assert.match(w.read(NOTE), /- \[aaaa1111\].*\n- \[bbbb2222\]\(workers\/bbbb2222\.md\) worker, pane w1:p3\n$/);
	assert.equal(w.hc().at(-1), LABELLED.replace("t9", "t12"));

	const missing = w.hook("SessionStart", "cccc3333", { source: "startup" }, { OGHAM_TASK: "repo/nope" });
	assert.equal(missing.systemMessage, 'ogham: Unknown ogham task "repo/nope".');
	assert.equal(missing.hookSpecificOutput, undefined);
	assert.equal(w.hc().at(-1), CLEARED);
});

test("OGHAM_TASK with a ticket URL joins a known ticket, else asks the model to start it", () => {
	const w = world();
	w.start(A);
	const known = w.hook("SessionStart", B, { source: "startup" }, { OGHAM_TASK: LINK });
	assert.match(w.context(known), /"ACME-42: Fix the sync" \(repo\/acme-42\) as worker/);
	assert.equal(w.worker(B).status, "idle");

	const url = "https://example.com/issues/ACME-77?it's=1";
	const fresh = w.hook("SessionStart", "cccc3333", { source: "startup" }, { OGHAM_TASK: url });
	assert.equal(fresh.systemMessage, undefined);
	assert.equal(
		w.context(fresh),
		[
			`Start an ogham task for ${url} before other work.`,
			`Look up its ID and title with your tools, then run: ogham-claude task --session cccc3333 --title "<ID>: <title>" --link 'https://example.com/issues/ACME-77?it'\\''s=1'`,
			"If you cannot read it, use the last part of the URL as the title.",
		].join("\n"),
	);
	assert.equal(existsSync(path.join(w.vault, "projects/repo/acme-77")), false);
});

test("print mode leaves the terminal's labels alone", () => {
	const w = world();
	const env = { CLAUDE_CODE_ENTRYPOINT: "sdk-cli" };
	w.hook("SessionStart", A, { source: "startup" }, env);
	w.start(B);
	w.hook("SessionStart", A, { source: "startup" }, { ...env, OGHAM_TASK: "repo/acme-42" });
	w.hook("SessionEnd", A, {}, env);
	assert.equal(w.worker(A).status, "closed");
	assert.deepEqual(w.hc(), [LABELLED]);
});

test("moving to another task marks the old worker note", () => {
	const w = world();
	w.start(A);
	const output = w.task(A, "--title", "Tidy the docs", "--project", "Notes", "--role", "orchestrator");
	assert.match(output, /"Tidy the docs" \(notes\/tidy-the-docs\) as orchestrator/);
	assert.equal(w.worker(A).status, "moved");
	assert.equal(w.worker(A, "projects/notes/tidy-the-docs").role, "orchestrator");
	// Without an https link the pane header has nothing to open.
	assert.equal(w.hc().at(-1), CLEARED);
	assert.match(w.task(B, "--join", "repo/acme-42"), /\(repo\/acme-42\) as worker/);
});

test("bad input fails with a reason", () => {
	const w = world();
	const fails = (args: string[], status: number, message: RegExp) => {
		const result = w.run(args);
		assert.equal(result.status, status);
		assert.match(result.stderr, message);
	};
	fails(["task", "--title", "x"], 1, /--session is required/);
	fails(["task", "--session", A, "--join", "repo/nope"], 1, /Unknown ogham task "repo\/nope"/);
	fails(["task", "--session", A, "--role", "boss"], 1, /Unknown role "boss"/);
	fails(["task", "--session", "../x", "--title", "x"], 1, /Bad session id/);
	fails(["task", "--session", A, "--done"], 1, /No ogham task bound/);
	fails(["task", "--session", A, "--nope"], 1, /--nope/);
	fails(["nope"], 2, /usage: ogham-claude hook/);
	assert.deepEqual(readdirSync(w.vault), []);
});

test("hooks never fail, even on bad input or a stuck sync", () => {
	const w = world();
	const broken = w.run(["hook"], "not json");
	assert.deepEqual([broken.status, broken.stdout], [0, ""]);

	mkdirSync(path.join(w.vault, ".git"));
	writeFileSync(path.join(w.vault, ".git", "ogham-sync-error"), "");
	assert.equal(w.hook("SessionStart", A, { source: "startup" }).systemMessage, `ogham: sync is stuck; resolve ${w.vault} by hand.`);

	const gone = { OGHAM_VAULT: path.join(w.root, "gone") };
	assert.deepEqual([w.hookRaw("SessionStart", A, {}, gone).status, w.hookRaw("SessionStart", A, {}, gone).stdout], [0, ""]);
	const result = w.run(["task", "--session", A, "--title", "x"], "", gone);
	assert.equal(result.status, 1);
	assert.match(result.stderr, /No ogham vault at/);
});

test("transcripts: ogham's own calls, thinking and subagents stay out of the run", () => {
	const lines = [
		user("Fix the sync"),
		assistant({ type: "thinking", thinking: "hmm" }),
		bookkeeping(A),
		assistant(text("Looking.")),
		assistant(call("b2", "Bash", { command: "grep -n flock ogham.sh", timeout: 5 })),
		result("b2", [text("12: flock"), { type: "image" }]),
		assistant(text("subagent chatter"), { isSidechain: true }),
		line({ type: "attachment", attachment: { type: "hook_additional_context" } }),
		line({ type: "api-request-blob", message: { role: "user", content: "a copy of the request" } }),
		result("b3", "x".repeat(2100)),
		slash("review", "the diff"),
		slash("task", "ACME-42"),
		'{"type":"user","message":{"role":"us',
	].join("");
	assert.deepEqual(serializeRun(parseEntries(lines)), {
		work: true,
		text: [
			"[User]: Fix the sync",
			"[Assistant]: Looking.",
			'[Assistant tool calls]: Bash(command="grep -n flock ogham.sh", timeout=5)',
			"[Tool result]: 12: flock",
			`[Tool result]: ${"x".repeat(2000)}\n\n[... 100 more characters truncated]`,
			"[User]: /review the diff",
		].join("\n\n"),
	});
	const bound = serializeRun(parseEntries(slash("task", "ACME-42") + bookkeeping(A) + assistant(text("Bound."))));
	assert.deepEqual(bound, { work: false, text: "[Assistant]: Bound." });
});

test("transcripts: the last prompt is the last thing the user typed", () => {
	const before = user("first") + assistant(text("answer"));
	const after = user([text("second")]) + result("b1", "tool output") + user([text("skill body")], { isMeta: true });
	assert.equal(lastPromptOffset(Buffer.from(before + after)), Buffer.byteLength(before));
	assert.equal(lastPromptOffset(Buffer.from(assistant(text("no prompt yet")))), 0);
});

test("a finished run is curated into the task note, wins and index", () => {
	const w = world();
	w.start(A);
	w.reply(CURATION);
	w.say(user("An earlier question"), assistant(text("An earlier answer")));
	w.say(user(`Fix the sync for ${LINK}`), bookkeeping(A));
	w.say(assistant(call("b2", "Bash", { command: "grep -n flock ogham.sh" })), result("b2", "12: flock"));
	w.say(assistant(text("Fixed: the timer now takes a lock.")));
	w.stop(A, "Fixed: the timer now takes a lock.");

	assert.equal(w.asked(), 1);
	const { args, input, env } = w.ask(1);
	assert.deepEqual(args.slice(0, 4), ["-p", "--model", "haiku", "--system-prompt"]);
	assert.match(args[4], /^You keep a task note current/);
	assert.deepEqual(args.slice(5), ["--tools", "", "--no-session-persistence", "--setting-sources", "project", "--output-format", "json"]);
	assert.equal(env, "");
	const transcript = input.split("<transcript>\n")[1];
	assert.equal(
		transcript,
		[
			`[User]: Fix the sync for ${LINK}`,
			'[Assistant tool calls]: Bash(command="grep -n flock ogham.sh")',
			"[Tool result]: 12: flock",
			"[Assistant]: Fixed: the timer now takes a lock.\n</transcript>",
		].join("\n\n"),
	);
	assert.match(input, /^<note>\n---\ntype: task\n/);

	const note = w.read(NOTE);
	assert.match(note, /^status: review$/m);
	assert.match(note, /## Status\n\nPatch is in review\.\n\n## Next\n\n- \[ \] merge it\n\n## Findings\n\n- \d{4}-\d\d-\d\d sync lives in ogham\.sh\n/);
	assert.match(note, /## Log\n\n- \S+ \S+ aaaa1111 fixed the sync\n- \S+ \S+ aaaa1111 win: Sync fixed\n/);
	const [win] = readdirSync(path.join(w.vault, "wins"));
	assert.match(win, /^\d{4}-\d\d-\d\d-sync-fixed\.md$/);
	assert.match(w.read(`wins/${win}`), /^task: projects\/repo\/acme-42\/acme-42\.md$/m);
	assert.match(w.read("wins.md"), /Sync fixed/);
	assert.match(w.read("index.md"), /ACME-42: Fix the sync\]\(projects\/repo\/acme-42\/acme-42\.md\) review/);
	assert.deepEqual([w.state(A).curated, w.state(A).stop], [readFileSync(w.transcript).length, undefined]);

	// The session wrote that run itself, so its own curation is not news to it; to another session it is.
	assert.equal(w.hook("UserPromptSubmit", A), undefined);
	w.task(B, "--join", "repo/acme-42");
	w.reply({ ...CURATION, status: "Merged.", win: null });
	w.say(user("Merge it"), assistant(text("Merged.")));
	w.stop(A, "Merged.");
	assert.equal(w.hook("UserPromptSubmit", A), undefined);
	assert.match(w.context(w.hook("UserPromptSubmit", B)), /^The ogham task note changed.*## Status\nMerged\./s);
});

test("the next run starts where the last ended, and a late last message is added", () => {
	const w = world();
	w.start(A);
	w.reply({ ...CURATION, win: null });
	w.say(user("Fix the sync"), assistant(text("Fixed.")));
	w.stop(A, "Fixed.");
	// The file ends in a line still being written, and lacks the last message.
	w.say(user("Now add a test"), assistant(call("b3", "Bash", { command: "bun test" })), result("b3", "1 pass"), '{"type":"assistant","mess');
	w.stop(A, "Added a test.");
	assert.equal(w.asked(), 2);
	assert.equal(
		w.ask(2).input.split("<transcript>\n")[1],
		'[User]: Now add a test\n\n[Assistant tool calls]: Bash(command="bun test")\n\n[Tool result]: 1 pass\n\n[Assistant]: Added a test.\n</transcript>',
	);
	assert.equal(w.state(A).curated, readFileSync(w.transcript).length - '{"type":"assistant","mess'.length);
});

test("a run that only binds the task is not curated", () => {
	const w = world();
	w.start(A);
	w.reply(CURATION);
	w.say(slash("task", "ACME-42"), bookkeeping(A), assistant(text("Bound.")));
	w.stop(A, "Bound.");
	assert.equal(w.asked(), 0);
	assert.equal(w.state(A).curated, readFileSync(w.transcript).length);
	assert.doesNotMatch(w.read(NOTE), /Patch is in review/);
	// A session with no task has nothing to curate.
	w.hook("Stop", B, { transcript_path: w.transcript, last_assistant_message: "x" });
	assert.equal(w.run(["curate", "--session", B]).status, 0);
	assert.equal(w.asked(), 0);
});

test("a failed curation is reported once, at the next prompt", () => {
	const w = world();
	w.start(A);
	w.reply("I cannot do that.");
	w.say(user("Fix the sync"), assistant(text("Fixed.")));
	w.stop(A, "Fixed.");
	assert.equal(w.hook("UserPromptSubmit", A).systemMessage, "ogham: curation failed: curator reply was not JSON");
	assert.equal(w.hook("UserPromptSubmit", A), undefined);

	w.reply("API Error: 429", { is_error: true });
	w.say(user("Again"), assistant(text("Done.")));
	w.stop(A, "Done.");
	const resumed = w.hook("SessionStart", A, { source: "resume" });
	assert.equal(resumed.systemMessage, "ogham: curation failed: side model: API Error: 429\nogham task: repo/acme-42");
	assert.match(w.read(NOTE), /## Status\n\n## Next\n/);
	assert.equal(w.state(A).curated, readFileSync(w.transcript).length);
});

test("settings pick the model, win guidance and artifact rules, or turn curation off", () => {
	const w = world();
	w.configure({
		model: "sonnet",
		winGuidance: "Tie each win to a team goal.",
		artifactRules: { tickets: ["^https://example\\.com/issues/[A-Z]+-\\d+"], docs: ["("] },
	});
	assert.equal(w.hook("SessionStart", A, { source: "startup" }).systemMessage, "ogham: bad artifactRules: (");
	w.start(A);
	w.reply(CURATION);
	w.say(user("Fix the sync"), assistant(text("Fixed.")));
	w.stop(A, "Fixed.");
	const { args } = w.ask(1);
	assert.equal(args[2], "sonnet");
	assert.match(args[4], /\n\nWin guidance from the user:\nTie each win to a team goal\.$/);
	const [win] = readdirSync(path.join(w.vault, "wins"));
	assert.match(w.read(`wins/${win}`), /^tickets: \["https:\/\/example\.com\/issues\/ACME-42"\]$/m);

	w.configure({ curate: false });
	w.say(user("More"), assistant(text("Done.")));
	w.stop(A, "Done.");
	assert.equal(w.asked(), 1);
	assert.equal(w.state(A).stop, undefined);
	assert.match(w.task(B, "--join", "repo/acme-42"), /acme-42\.md\. Edit it only when the user asks\.$/m);
});

test("done promotes the task's knowledge, closes it and lets the session go", () => {
	const w = world();
	w.start(A);
	w.reply({
		topics: [{ slug: "Sync Timer", title: "Sync timer", summary: "How ogham sync runs", entries: ["sync lives in ogham.sh"] }],
		win: { title: "Sync shipped", summary: "The timer holds a lock", impact: "No overlapping syncs", evidence: [] },
	});
	assert.equal(w.task(A, "--done"), "Closed repo/acme-42. Wrote topics/sync-timer.md, wins.\n");
	const { args, input } = w.ask(1);
	assert.match(args[4], /^A task just closed/);
	assert.match(input, /^<note>\n---\ntype: task\n[\s\S]*<topics>\nnone\n<\/topics>/);

	const note = w.read(NOTE);
	assert.match(note, /^status: done\nlink: .*\ncreated: \S+\nclosed: \S+\nupdated: \S+$/m);
	assert.match(note, /## Log\n\n- \S+ \S+ aaaa1111 topics: sync-timer\n- \S+ \S+ aaaa1111 win: Sync shipped\n/);
	assert.match(w.read("topics/sync-timer.md"), /# Sync timer\n\nHow ogham sync runs\n\n## \S+\n\n- sync lives in ogham\.sh \(\[ACME-42: Fix the sync\]\(\.\.\/projects\/repo\/acme-42\/acme-42\.md\)\)\n$/);
	assert.equal(readdirSync(path.join(w.vault, "wins")).length, 1);
	assert.match(w.read("index.md"), /## Done\n\n- \[ACME-42: Fix the sync\]/);
	assert.equal(w.worker(A).status, "done");
	assert.deepEqual(w.hc(), [LABELLED, CLEARED]);

	// The session is free again: nothing to show, nothing to curate, no state left behind.
	assert.equal(w.task(A), "No ogham task bound.\n");
	assert.equal(existsSync(path.join(w.root, "home/.local/state/ogham/claude", `${A}.json`)), false);
	w.say(user("One more thing"), assistant(text("Done.")));
	w.stop(A, "Done.");
	assert.equal(w.asked(), 1);

	// A task still closes when the side model's reply is no use.
	w.task(B, "--title", "Tidy the docs");
	w.reply("I cannot do that.");
	assert.equal(w.task(B, "--done"), "Closed repo/tidy-the-docs. Promotion failed: promotion reply was not JSON.\n");
	assert.match(w.read("projects/repo/tidy-the-docs/tidy-the-docs.md"), /^status: done$/m);
});

test("a new session is offered open tasks and assigned tickets", () => {
	const w = world();
	const C = "cccc3333";
	w.start(A);
	w.task(B, "--title", "Tidy the docs", "--project", "Notes");
	w.task("dddd4444", "--title", "Old and closed");
	w.reply({ topics: [], win: null });
	w.task("dddd4444", "--done");
	const older = path.join(w.vault, "projects/notes/tidy-the-docs/tidy-the-docs.md");
	writeFileSync(older, readFileSync(older, "utf8").replace(/^created: .*$/m, "created: 2020-01-01T00:00"));
	const start = (env: Record<string, string> = {}, more: object = { source: "startup" }) => w.hook("SessionStart", C, more, env);

	// Not asked for: nothing is offered.
	assert.equal(start(), undefined);

	w.configure({ askOnStart: true, taskSource: { command: ["tickets"], label: "mine" } });
	w.assign([
		{ id: "ACME-42", title: "Fix the sync", url: LINK },
		{ id: "ACME-50", title: "It's new", url: "https://example.com/issues/ACME-50" },
		{ id: "T9", title: "No link" },
	]);
	const offer = start();
	assert.equal(
		offer.systemMessage,
		[
			"ogham: no task for this session. Type /task <number>, a title or a ticket URL.",
			"1 repo: ACME-42: Fix the sync",
			"2 notes: Tidy the docs",
			"3 ACME-50: It's new (mine)",
			"4 T9: No link (mine)",
		].join("\n"),
	);
	assert.equal(
		w.context(offer),
		[
			"This session has no ogham task. The user was shown this numbered list and can pick from it with /task <number>:",
			`1. repo: ACME-42: Fix the sync: ogham-claude task --session ${C} --join repo/acme-42`,
			`2. notes: Tidy the docs: ogham-claude task --session ${C} --join notes/tidy-the-docs`,
			`3. ACME-50: It's new (mine): ogham-claude task --session ${C} --title 'ACME-50: It'\\''s new' --link 'https://example.com/issues/ACME-50'`,
			`4. T9: No link (mine): ogham-claude task --session ${C} --title 'T9: No link' --id t9`,
			"Unless the user's first message picks a task or says it needs none, ask once which task this session is for before other work, with these as the choices and none as the last.",
		].join("\n"),
	);
	assert.equal(start({}, { source: "clear" }).systemMessage, offer.systemMessage);

	// Resumed, print-mode and worker sessions are never asked; neither is one that already has its task.
	assert.equal(start({}, { source: "resume" }), undefined);
	assert.equal(start({ CLAUDE_CODE_ENTRYPOINT: "sdk-cli" }), undefined);
	assert.equal(start({ OGHAM_TASK: "repo/acme-42" }).systemMessage, "ogham task: repo/acme-42");
	assert.equal(w.hook("SessionStart", A, { source: "startup" }).systemMessage, "ogham task: repo/acme-42");

	// The picked item with no URL takes its slug from its id, so the list knows it as tracked.
	assert.match(w.task("eeee5555", "--title", "T9: No link", "--id", "t9"), /\(repo\/t9\) as worker/);
	const next = w.hook("SessionStart", "ffff6666", { source: "startup" }).systemMessage;
	assert.match(next, /^\d repo: T9: No link$/m);
	assert.doesNotMatch(next, /T9: No link \(mine\)/);
});

test("the ticket list is refreshed for the next session, and a failure is reported", () => {
	const w = world();
	w.configure({ askOnStart: true, taskSource: { command: ["tickets"] } });
	w.assign([{ id: "ACME-50", title: "New thing" }], false);
	assert.equal(w.run(["source"]).status, 0);
	assert.deepEqual(JSON.parse(readFileSync(w.cache, "utf8")), [{ id: "ACME-50", title: "New thing" }]);
	assert.equal(w.hook("SessionStart", A, { source: "startup" }).systemMessage.split("\n")[1], "1 ACME-50: New thing (assigned)");

	writeFileSync(`${w.tickets}.err`, "warming up\nboom");
	assert.equal(w.run(["source"]).status, 0);
	const lines = w.hook("SessionStart", A, { source: "startup" }).systemMessage.split("\n");
	assert.deepEqual(lines.slice(0, 3), [
		"ogham: task source failed: boom",
		"ogham: no task for this session. Type /task <number>, a title or a ticket URL.",
		"1 ACME-50: New thing (assigned)",
	]);
});
