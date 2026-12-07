// Turns part of a Claude Code transcript (JSON lines) into the text the curator reads.

const TOOL_RESULT_MAX = 2_000;
const NEWLINE = 10;

interface Block {
	type: string;
	text?: string;
	id?: string;
	name?: string;
	input?: Record<string, unknown>;
	tool_use_id?: string;
	content?: string | Block[];
}

export interface Entry {
	type: string;
	isMeta?: boolean;
	isSidechain?: boolean;
	message?: { content?: string | Block[] };
}

export interface Run {
	text: string;
	/** False when the run held nothing but ogham's own bookkeeping. */
	work: boolean;
}

function parseLine(line: string): Entry | undefined {
	try {
		const entry: unknown = JSON.parse(line);
		return entry && typeof entry === "object" && typeof (entry as Entry).type === "string" ? (entry as Entry) : undefined;
	} catch {
		// The file can end in a line that is still being written.
		return undefined;
	}
}

export function parseEntries(lines: string): Entry[] {
	return lines.split("\n").flatMap((line) => parseLine(line) ?? []);
}

function blocks(entry: Entry): Block[] {
	const content = entry.message?.content;
	if (typeof content === "string") return [{ type: "text", text: content }];
	return Array.isArray(content) ? content : [];
}

/** Something the user typed, as opposed to a tool result or text a skill or hook put in. */
function isPrompt(entry: Entry): boolean {
	if (entry.type !== "user" || entry.isMeta || entry.isSidechain) return false;
	const parts = blocks(entry);
	return parts.some((block) => block.type === "text") && !parts.some((block) => block.type === "tool_result");
}

/** Byte offset of the last line the user typed, or 0 when there is none. */
export function lastPromptOffset(data: Buffer): number {
	let found = 0;
	for (let start = 0; start < data.length; ) {
		const newline = data.indexOf(NEWLINE, start);
		const end = newline === -1 ? data.length : newline;
		const entry = parseLine(data.toString("utf8", start, end));
		if (entry && isPrompt(entry)) found = start;
		start = end + 1;
	}
	return found;
}

/** Claude Code stores a typed slash command as tags; this gives back "/name args". */
function promptText(text: string): string {
	const name = /<command-name>(.*?)<\/command-name>/s.exec(text)?.[1];
	if (!name) return text;
	return `${name} ${/<command-args>(.*?)<\/command-args>/s.exec(text)?.[1] ?? ""}`.trim();
}

/** The calls ogham itself asks for: the task skill and the ogham-claude command. */
function isBookkeeping(block: Block): boolean {
	if (block.name === "Skill") return block.input?.skill === "task";
	return block.name === "Bash" && /\bogham-claude task\b/.test(String(block.input?.command ?? ""));
}

function resultText(content: Block["content"]): string {
	if (typeof content === "string") return content;
	return (content ?? []).flatMap((block) => (block.type === "text" && block.text ? [block.text] : [])).join("\n");
}

function truncate(text: string): string {
	if (text.length <= TOOL_RESULT_MAX) return text;
	return `${text.slice(0, TOOL_RESULT_MAX)}\n\n[... ${text.length - TOOL_RESULT_MAX} more characters truncated]`;
}

function callText(block: Block): string {
	const args = Object.entries(block.input ?? {}).map(([key, value]) => `${key}=${JSON.stringify(value)}`);
	return `${block.name}(${args.join(", ")})`;
}

/** Writes the run in the form pi's serializer gives its curator, without thinking, subagent turns or ogham's own calls. */
export function serializeRun(entries: Entry[]): Run {
	const parts: string[] = [];
	const dropped = new Set<string>();
	let work = false;
	for (const entry of entries) {
		if (entry.isSidechain || entry.isMeta || (entry.type !== "user" && entry.type !== "assistant")) continue;
		for (const block of blocks(entry)) {
			if (block.type === "text" && block.text && entry.type === "assistant") {
				parts.push(`[Assistant]: ${block.text}`);
			} else if (block.type === "text" && block.text) {
				const text = promptText(block.text);
				if (text === "/task" || text.startsWith("/task ")) continue;
				parts.push(`[User]: ${text}`);
				work = true;
			} else if (block.type === "tool_use" && isBookkeeping(block)) {
				if (block.id) dropped.add(block.id);
			} else if (block.type === "tool_use") {
				parts.push(`[Assistant tool calls]: ${callText(block)}`);
				work = true;
			} else if (block.type === "tool_result" && !dropped.has(block.tool_use_id ?? "")) {
				const text = resultText(block.content);
				if (text) parts.push(`[Tool result]: ${truncate(text)}`);
			}
		}
	}
	return { text: parts.join("\n\n"), work };
}
