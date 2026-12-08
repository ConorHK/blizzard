import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import * as path from "node:path";
import { test } from "node:test";
import aiHooks from "./hooks/pi-adapter.ts";

const DENY = { hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: "not here" } };

/** A pi agent folder with the given hooks, and a `log` command that records its call and prints a canned reply. */
function world(hooks: (log: (name: string) => string) => object) {
	const dir = realpathSync(mkdtempSync(path.join(tmpdir(), "ai-hooks-")));
	const agent = path.join(dir, "agent");
	mkdirSync(agent);
	const script = [
		"#!/bin/sh",
		"input=$(cat)",
		`printf '%s\\t%s\\t%s\\n' "$1" "$AI_HARNESS" "$input" >> ${dir}/log`,
		`[ -f ${dir}/$1.reply ] && cat ${dir}/$1.reply`,
		`exit "$(cat ${dir}/$1.exit 2>/dev/null || echo 0)"`,
	];
	writeFileSync(path.join(dir, "log.sh"), `${script.join("\n")}\n`, { mode: 0o755 });
	writeFileSync(path.join(agent, "ai-hooks.json"), JSON.stringify(hooks((name) => `${dir}/log.sh ${name}`)));
	const reply = (name: string, value: unknown) => writeFileSync(path.join(dir, `${name}.reply`), typeof value === "string" ? value : JSON.stringify(value));
	/** The calls so far, as [hook, harness, input], and forgets them. */
	const calls = () => {
		const file = path.join(dir, "log");
		const lines = existsSync(file) ? readFileSync(file, "utf8").trim().split("\n") : [];
		writeFileSync(file, "");
		return lines.filter(Boolean).map((line) => {
			const [name, harness, input] = line.split("\t");
			return [name, harness, JSON.parse(input)] as [string, string, Record<string, unknown>];
		});
	};
	return { dir, agent, reply, calls };
}

/** The adapter loaded into a stand-in pi; `emit` calls the handler an event has, if any. */
function load(agent: string, mode = "tui") {
	process.env.PI_CODING_AGENT_DIR = agent;
	const handlers = new Map<string, (event: object, ctx: object) => Promise<unknown>>();
	aiHooks({ on: (event: string, handler: never) => handlers.set(event, handler) } as never);
	const notes: string[] = [];
	const branch = [
		{ type: "message", message: { role: "user", content: "fix it" } },
		{ type: "message", message: { role: "assistant", content: [{ type: "thinking", thinking: "hm" }, { type: "text", text: "Fixed." }] } },
		{ type: "custom", customType: "x" },
	];
	const ctx = {
		mode,
		hasUI: mode === "tui" || mode === "rpc",
		cwd: "/repo",
		sessionManager: { getSessionId: () => "s1", getSessionFile: () => "/sessions/s1.jsonl", getBranch: () => branch },
		ui: { notify: (text: string) => notes.push(text) },
	};
	const emit = (event: string, fields: object = {}) => handlers.get(event)?.(fields, ctx);
	return { handlers, notes, emit };
}

test("session and prompt hooks reach the user and the model", async () => {
	const w = world((log) => ({
		SessionStart: [{ command: log("start") }, { command: log("tty"), interactive: true }],
		UserPromptSubmit: [{ command: log("prompt") }],
	}));
	w.reply("start", { systemMessage: "hello user", hookSpecificOutput: { hookEventName: "SessionStart", additionalContext: "context A" } });
	w.reply("prompt", "context B\n");
	const pi = load(w.agent);

	await pi.emit("session_start", { reason: "startup" });
	const base = { session_id: "s1", transcript_path: "/sessions/s1.jsonl", cwd: "/repo", permission_mode: "auto" };
	assert.deepEqual(w.calls(), [
		["start", "pi", { hook_event_name: "SessionStart", ...base, source: "startup" }],
		["tty", "pi", { hook_event_name: "SessionStart", ...base, source: "startup" }],
	]);
	assert.deepEqual(pi.notes, ["hello user"]);

	assert.deepEqual(await pi.emit("input", { source: "interactive", text: "fix it" }), { action: "continue" });
	assert.deepEqual(w.calls(), [["prompt", "pi", { hook_event_name: "UserPromptSubmit", ...base, prompt: "fix it" }]]);

	// The model gets what the hooks said once, when the run starts.
	assert.deepEqual(await pi.emit("before_agent_start"), { message: { customType: "ai-hooks", content: "context A\n\ncontext B", display: false } });
	assert.equal(await pi.emit("before_agent_start"), undefined);

	// A reload keeps the session; /new is Claude Code's clear; an extension's message is no prompt.
	await pi.emit("session_start", { reason: "reload" });
	assert.deepEqual(w.calls(), []);
	await pi.emit("session_start", { reason: "new" });
	assert.deepEqual(w.calls().map(([name, , input]) => [name, input.source]), [["start", "clear"], ["tty", "clear"]]);
	assert.deepEqual(await pi.emit("input", { source: "extension", text: "follow up" }), { action: "continue" });
	assert.deepEqual(w.calls(), []);

	// A print run or a subagent borrows the terminal: no interactive hook, and nobody to notify.
	const headless = load(w.agent, "print");
	await headless.emit("session_start", { reason: "startup" });
	assert.deepEqual(w.calls().map(([name]) => name), ["start"]);
	assert.deepEqual(headless.notes, []);
});

test("tool hooks see Claude Code's tool names and can refuse a call", async () => {
	const w = world((log) => ({
		PreToolUse: [{ matcher: "Bash|mcp__.*", command: log("guard") }],
		PostToolUse: [{ matcher: "Bash", command: log("after") }],
	}));
	const pi = load(w.agent, "print");
	const seen = () => w.calls().map(([name, , input]) => [name, input.tool_name, input.tool_input]);

	assert.equal(await pi.emit("tool_call", { toolName: "bash", input: { command: "ls" } }), undefined);
	assert.deepEqual(seen(), [["guard", "Bash", { command: "ls" }]]);
	await pi.emit("tool_call", { toolName: "read", input: { path: "a" } });
	// pi-mcp-adapter's two shapes, and its status call, which names no tool.
	await pi.emit("tool_call", { toolName: "mcp__builder_mcp", input: { tool: "CRAddComment", args: { id: 1 } } });
	await pi.emit("tool_call", { toolName: "mcp", input: { tool: "ListThings", server: "tickets", args: {} } });
	await pi.emit("tool_call", { toolName: "mcp", input: { search: "x" } });
	assert.deepEqual(seen(), [
		["guard", "mcp__builder_mcp__CRAddComment", { id: 1 }],
		["guard", "mcp__tickets__ListThings", {}],
	]);

	w.reply("guard", DENY);
	assert.deepEqual(await pi.emit("tool_call", { toolName: "bash", input: { command: "rm -rf /" } }), { block: true, reason: "not here" });
	// A hook that fails or prints nonsense decides nothing, as in Claude Code.
	writeFileSync(path.join(w.dir, "guard.exit"), "3");
	assert.equal(await pi.emit("tool_call", { toolName: "bash", input: { command: "ls" } }), undefined);
	writeFileSync(path.join(w.dir, "guard.exit"), "0");
	w.reply("guard", "{ not json");
	assert.equal(await pi.emit("tool_call", { toolName: "bash", input: { command: "ls" } }), undefined);
	w.calls();

	await pi.emit("tool_result", { toolName: "bash", input: { command: "ls" }, content: [{ type: "text", text: "a" }], isError: false });
	await pi.emit("tool_result", { toolName: "read", input: { path: "a" }, content: [], isError: false });
	assert.deepEqual(w.calls().map(([name, , input]) => [name, input.tool_name, input.tool_response]), [
		["after", "Bash", { content: [{ type: "text", text: "a" }], is_error: false }],
	]);
});

test("stop and end hooks follow the run and the session", async () => {
	const w = world((log) => ({ Stop: [{ command: log("stop") }], SessionEnd: [{ command: log("end") }] }));
	const pi = load(w.agent);
	await pi.emit("agent_settled", { aborted: false });
	await pi.emit("agent_settled", { aborted: true });
	assert.deepEqual(w.calls().map(([name, , input]) => [name, input.last_assistant_message]), [["stop", "Fixed."]]);
	for (const reason of ["quit", "reload", "new"]) await pi.emit("session_shutdown", { reason });
	assert.deepEqual(w.calls().map(([name, , input]) => [name, input.reason]), [["end", "exit"], ["end", "clear"]]);
});

test("only events with hooks get a handler, and a slow hook holds nothing up", async () => {
	const w = world(() => ({
		SessionStart: [{ command: "sleep 5", timeout: 1 }],
		PostToolUse: [{ command: "sleep 5", async: true }],
	}));
	const pi = load(w.agent);
	assert.deepEqual([...pi.handlers.keys()].sort(), ["before_agent_start", "session_start", "tool_result"]);
	const started = Date.now();
	await pi.emit("tool_result", { toolName: "bash", input: {}, content: [], isError: false });
	assert.ok(Date.now() - started < 1000, "an async hook is not waited for");
	await pi.emit("session_start", { reason: "startup" });
	assert.ok(Date.now() - started < 3000, "a hook past its timeout is stopped");

	assert.deepEqual([...load(path.join(w.dir, "missing")).handlers.keys()], []);
});

test("real pi runs the hooks", { skip: !process.env.PI_BIN }, () => {
	const w = world((log) => ({
		SessionStart: [{ command: log("start") }],
		UserPromptSubmit: [{ command: log("prompt") }],
		PreToolUse: [{ matcher: "Bash", command: log("guard") }],
		PostToolUse: [{ command: log("after") }],
		Stop: [{ command: log("stop") }],
		SessionEnd: [{ command: log("end") }],
	}));
	w.reply("start", { hookSpecificOutput: { hookEventName: "SessionStart", additionalContext: "HOOK-CONTEXT from the start hook" } });
	const ran = path.join(w.dir, "ran");
	const run = () => {
		const args = ["--no-session", "--offline", "-ne", "-ns", "-np", "-nc", "--no-themes"];
		args.push("-e", path.resolve("fake-provider.ts"), "-e", path.resolve("hooks/pi-adapter.ts"), "--model", "fake/echo", "-p", "go");
		const env = { PATH: process.env.PATH, HOME: w.dir, PI_CODING_AGENT_DIR: w.agent, FAKE_BASH: `touch ${ran}` };
		const result = spawnSync(process.env.PI_BIN as string, args, { cwd: w.dir, env, encoding: "utf8", timeout: 120_000 });
		assert.equal(result.status, 0, result.stderr);
		return result.stdout.trim();
	};

	// The model sees the start hook's context, and the bash call passes the guard.
	assert.equal(run(), "saw the hook's context");
	assert.equal(existsSync(ran), true);
	const calls = w.calls();
	assert.deepEqual(calls.map(([name]) => name), ["start", "prompt", "guard", "after", "stop", "end"]);
	assert.deepEqual(calls.map(([, harness]) => harness), Array(6).fill("pi"));
	const input = Object.fromEntries(calls.map(([name, , fields]) => [name, fields]));
	assert.deepEqual([input.start.source, input.prompt.prompt, input.end.reason], ["startup", "go", "exit"]);
	assert.deepEqual([input.guard.tool_name, input.guard.tool_input], ["Bash", { command: `touch ${ran}` }]);
	assert.equal(input.after.tool_name, "Bash");
	assert.equal(input.stop.last_assistant_message, "saw the hook's context");
	assert.equal(input.guard.cwd, w.dir);

	// A refused call does not run.
	spawnSync("rm", [ran]);
	w.reply("guard", DENY);
	run();
	assert.equal(existsSync(ran), false);
	assert.deepEqual(w.calls().map(([name]) => name), ["start", "prompt", "guard", "stop", "end"]);
});
