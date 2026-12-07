import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import * as path from "node:path";
import { test } from "node:test";

const cli = process.env.OGHAM_CLAUDE ?? "ogham-claude";
const A = "aaaa1111-0000-4000-8000-000000000000";
const B = "bbbb2222-0000-4000-8000-000000000000";
const LINK = "https://example.com/issues/ACME-42";
const NOTE = "projects/repo/acme-42/acme-42.md";
const CLEARED = "label t9 ogham.link= ogham.title=";
const LABELLED = `label t9 ogham.link=${LINK} ogham.title=ACME-42: Fix the sync`;

/** A vault, a repo and a fake hc that logs its arguments. */
function world() {
	const root = realpathSync(mkdtempSync(path.join(tmpdir(), "ogham-claude-")));
	const vault = path.join(root, "vault");
	const repo = path.join(root, "repo");
	const calls = path.join(root, "hc.log");
	mkdirSync(vault);
	mkdirSync(path.join(repo, ".git"), { recursive: true });
	mkdirSync(path.join(root, "bin"));
	writeFileSync(path.join(root, "bin", "hc"), `#!/bin/sh\necho "$*" >> ${calls}\n`, { mode: 0o755 });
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
	const context = (reply: { hookSpecificOutput?: { additionalContext?: string } } | undefined) =>
		reply?.hookSpecificOutput?.additionalContext ?? "";
	return { root, vault, repo, run, hookRaw, hook, task, start, read, worker, hc, context };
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
	assert.match(output, new RegExp(`^Task note: ${path.join(w.vault, NOTE)}\\. Edit it only when the user asks\\.$`, "m"));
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
	fails(["task", "--session", A, "--done"], 1, /--done/);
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
