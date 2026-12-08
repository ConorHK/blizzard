// Runs the hooks every harness shares (programs.ai.hooks) in pi. A hook speaks Claude Code's hook
// protocol: the event as JSON on stdin, and an optional JSON reply on stdout.
import { spawn } from "node:child_process";
import { readFileSync } from "node:fs";
import * as path from "node:path";
import { type ExtensionAPI, type ExtensionContext, getAgentDir } from "@earendil-works/pi-coding-agent";

interface Hook {
	command: string;
	/** A pattern the whole tool name must match; tool events only. */
	matcher?: string;
	/** Started and left alone: its reply is not read. */
	async?: boolean;
	/** Only in a session a person sits at. */
	interactive?: boolean;
	/** Seconds before the hook is stopped. */
	timeout?: number;
}

interface Reply {
	/** False from UserPromptSubmit: the prompt stays in the conversation and starts no run. */
	continue?: boolean;
	stopReason?: string;
	systemMessage?: string;
	hookSpecificOutput?: { additionalContext?: string; permissionDecision?: string; permissionDecisionReason?: string };
}

const TIMEOUT_S = 60;
// pi's names for the events and tools that Claude Code has too. A reload keeps the session, so it starts and ends none.
const STARTS: Record<string, string> = { startup: "startup", resume: "resume", new: "clear", fork: "fork" };
const ENDS: Record<string, string> = { quit: "exit", resume: "resume", new: "clear", fork: "fork" };
const TOOLS: Record<string, string> = { bash: "Bash", read: "Read", edit: "Edit", write: "Write", grep: "Grep", find: "Glob", ls: "LS" };

function readHooks(): Record<string, Hook[]> {
	try {
		return JSON.parse(readFileSync(path.join(getAgentDir(), "ai-hooks.json"), "utf8")) as Record<string, Hook[]>;
	} catch {
		return {};
	}
}

/** The reply a hook printed: JSON, or plain text, which the session events take as context. */
function parseReply(out: string): Reply {
	const text = out.trim();
	if (!text.startsWith("{")) return text ? { hookSpecificOutput: { additionalContext: text } } : {};
	try {
		return JSON.parse(text) as Reply;
	} catch {
		return {};
	}
}

/** Runs one hook. A hook that fails, hangs or prints nonsense replies nothing, as in Claude Code. */
function run(hook: Hook, payload: object): Promise<Reply> {
	return new Promise((resolve) => {
		const child = spawn("sh", ["-c", hook.command], {
			env: { ...process.env, AI_HARNESS: "pi" },
			stdio: ["pipe", "pipe", "ignore"],
		});
		let out = "";
		const timer = setTimeout(() => child.kill(), (hook.timeout ?? TIMEOUT_S) * 1000);
		child.stdout.on("data", (chunk) => (out += chunk));
		child.on("error", () => {
			clearTimeout(timer);
			resolve({});
		});
		child.on("close", (code) => {
			clearTimeout(timer);
			resolve(code === 0 ? parseReply(out) : {});
		});
		// A hook may exit without reading its input.
		child.stdin.on("error", () => undefined);
		child.stdin.end(JSON.stringify(payload));
	});
}

/** The tool as Claude Code names it, so one matcher serves both: built-ins by name, MCP calls as mcp__<server>__<tool>. */
function toolCall(name: string, input: unknown): { tool_name: string; tool_input: unknown } {
	const call = (input ?? {}) as { tool?: unknown; server?: unknown; args?: unknown };
	// pi-mcp-adapter's `mcp` tool names the server in its input, its `mcp__<server>` tools in their own name.
	if ((name === "mcp" || name.startsWith("mcp__")) && typeof call.tool === "string") {
		const server = name === "mcp" ? (typeof call.server === "string" ? call.server : "unknown") : name.slice(5);
		return { tool_name: `mcp__${server}__${call.tool}`, tool_input: call.args ?? {} };
	}
	return { tool_name: TOOLS[name] ?? name, tool_input: input };
}

function matches(hook: Hook, tool: string): boolean {
	if (!hook.matcher) return true;
	try {
		return new RegExp(`^(?:${hook.matcher})$`).test(tool);
	} catch {
		return false;
	}
}

function lastAssistantText(ctx: ExtensionContext): string {
	const branch = ctx.sessionManager.getBranch();
	for (let i = branch.length - 1; i >= 0; i--) {
		const entry = branch[i] as { type: string; message?: { role?: string; content?: unknown } };
		if (entry.type !== "message" || entry.message?.role !== "assistant" || !Array.isArray(entry.message.content)) continue;
		return (entry.message.content as { type?: string; text?: string }[])
			.flatMap((block) => (block.type === "text" && block.text ? [block.text] : []))
			.join("\n");
	}
	return "";
}

export default function aiHooks(pi: ExtensionAPI) {
	const hooks = readHooks();
	const has = (event: string) => (hooks[event]?.length ?? 0) > 0;
	// What hooks want the model to know, held until the next run starts.
	let context: string[] = [];

	async function fire(event: string, ctx: ExtensionContext, fields: object, tool?: string): Promise<Reply[]> {
		const payload = {
			hook_event_name: event,
			session_id: ctx.sessionManager.getSessionId(),
			transcript_path: ctx.sessionManager.getSessionFile(),
			cwd: ctx.cwd,
			// pi asks for no permission, which is what Claude Code calls auto mode.
			permission_mode: "auto",
			...fields,
		};
		const replies: Reply[] = [];
		for (const hook of hooks[event] ?? []) {
			// Subagents and print runs share a terminal they do not own.
			if (hook.interactive && ctx.mode !== "tui") continue;
			if (tool !== undefined && !matches(hook, tool)) continue;
			if (hook.async) void run(hook, payload);
			else replies.push(await run(hook, payload));
		}
		return replies;
	}

	/** Shows what the hooks said to the user, and keeps what they said to the model. */
	function take(ctx: ExtensionContext, replies: Reply[]): void {
		for (const reply of replies) {
			if (reply.systemMessage && ctx.hasUI) ctx.ui.notify(reply.systemMessage, "info");
			const said = reply.hookSpecificOutput?.additionalContext;
			if (said) context.push(said);
		}
	}

	if (has("SessionStart")) {
		pi.on("session_start", async (event, ctx) => {
			const source = STARTS[event.reason];
			if (source) take(ctx, await fire("SessionStart", ctx, { source }));
		});
	}
	if (has("UserPromptSubmit")) {
		pi.on("input", async (event, ctx) => {
			// What an extension sends is not something the user typed.
			if (event.source === "extension") return { action: "continue" };
			const replies = await fire("UserPromptSubmit", ctx, { prompt: event.text });
			take(ctx, replies);
			const stopped = replies.find((reply) => reply.continue === false);
			if (!stopped) return { action: "continue" };
			// As in Claude Code, the model reads the prompt when the next run starts.
			pi.sendMessage({ customType: "ai-hooks-prompt", content: event.text, display: true }, { triggerTurn: false });
			if (stopped.stopReason && ctx.hasUI) ctx.ui.notify(stopped.stopReason, "info");
			return { action: "handled" };
		});
	}
	if (has("SessionStart") || has("UserPromptSubmit") || has("PostToolUse") || has("Stop")) {
		pi.on("before_agent_start", async () => {
			if (context.length === 0) return;
			const content = context.join("\n\n");
			context = [];
			return { message: { customType: "ai-hooks", content, display: false } };
		});
	}
	if (has("PreToolUse")) {
		pi.on("tool_call", async (event, ctx) => {
			// pi blocks a tool whose handler throws, and a broken hook must not stop the session.
			try {
				const call = toolCall(event.toolName, event.input);
				const replies = await fire("PreToolUse", ctx, call, call.tool_name);
				const denied = replies.find((reply) => reply.hookSpecificOutput?.permissionDecision === "deny");
				if (denied) return { block: true, reason: denied.hookSpecificOutput?.permissionDecisionReason ?? "A hook refused this call." };
			} catch {
				return;
			}
		});
	}
	if (has("PostToolUse")) {
		pi.on("tool_result", async (event, ctx) => {
			const call = toolCall(event.toolName, event.input);
			const fields = { ...call, tool_response: { content: event.content, is_error: event.isError } };
			take(ctx, await fire("PostToolUse", ctx, fields, call.tool_name));
		});
	}
	if (has("Stop")) {
		pi.on("agent_settled", async (event, ctx) => {
			// Claude Code runs no Stop hook for a run the user interrupted.
			if (!event.aborted) take(ctx, await fire("Stop", ctx, { last_assistant_message: lastAssistantText(ctx) }));
		});
	}
	if (has("SessionEnd")) {
		pi.on("session_shutdown", async (event, ctx) => {
			const reason = ENDS[event.reason];
			if (reason) await fire("SessionEnd", ctx, { reason });
		});
	}
}
