// Task and worker notes on disk, shared by every agent harness.
import { existsSync } from "node:fs";
import { mkdir, readdir, readFile, rename, writeFile } from "node:fs/promises";
import * as path from "node:path";
import { firstOpen, renderIndex, type TaskRow } from "./curate.ts";
import { withLock } from "./lock.ts";
import { appendLines, parseNote, renderNote } from "./note.ts";
import {
	formatRef,
	type NewTask,
	parseRef,
	readFrontmatter,
	renderTask,
	renderWorker,
	type Role,
	setFrontmatter,
	stamp,
	type TaskRef,
	taskDir,
	taskNotePath,
	type WorkerInfo,
	workerLine,
	workerNotePath,
	workerSummary,
} from "./vault.ts";

export const WINS = "wins.md";
// ogham sync writes it when a rebase conflicts.
export const SYNC_ERROR = ".git/ogham-sync-error";
const INDEX = "index.md";

export interface Binding {
	ref: TaskRef;
	title: string;
	role: Role;
}

export interface BindRequest extends Binding {
	goal?: string;
	link?: string;
	parent?: string;
}

/** What a worker note records about the session's own process. */
export type Seat = Omit<WorkerInfo, "ref" | "role" | "parent" | "now">;

export type Store = ReturnType<typeof openStore>;

export function openStore(vault: string) {
	const abs = (relative: string) => path.join(vault, relative);

	async function read(file: string): Promise<string | undefined> {
		return readFile(file, "utf8").catch(() => undefined);
	}

	/** Temp file plus rename; sync never sees halves. */
	async function save(file: string, text: string): Promise<void> {
		const temp = `${file}.${process.pid}.tmp`;
		await writeFile(temp, text);
		await rename(temp, file);
	}

	/** Rereads under the lock, so slow callers never clobber. */
	async function edit(file: string, change: (text: string) => string): Promise<void> {
		await withLock(file, async () => save(file, change(await readFile(file, "utf8"))));
	}

	async function createOnce(file: string, text: string): Promise<boolean> {
		await mkdir(path.dirname(file), { recursive: true });
		try {
			await writeFile(file, text, { flag: "wx" });
			return true;
		} catch (error) {
			if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
			return false;
		}
	}

	async function taskRows(): Promise<TaskRow[]> {
		const projects = abs("projects");
		const rows: TaskRow[] = [];
		for (const project of existsSync(projects) ? await readdir(projects) : []) {
			for (const slug of await readdir(path.join(projects, project)).catch(() => [] as string[])) {
				const file = path.posix.join("projects", project, slug, `${slug}.md`);
				const text = await read(abs(file));
				if (!text) continue;
				const fields = readFrontmatter(text);
				const value = (key: string) => fields[key] || undefined;
				rows.push({
					project,
					file,
					title: /^# (.+)$/m.exec(text)?.[1] ?? slug,
					status: fields.status ?? "active",
					updated: fields.updated ?? fields.created ?? "",
					next: firstOpen(text),
					closed: value("closed"),
					resolved: value("resolved"),
					initiative: value("initiative"),
					closeAfter: value("close_after"),
					impactAfter: value("impact_after"),
				});
			}
		}
		return rows;
	}

	async function writeIndex(): Promise<void> {
		const rows = await taskRows();
		await withLock(abs(INDEX), () => save(abs(INDEX), renderIndex(rows, existsSync(abs(WINS)))));
	}

	/** True when this call wrote the task note. */
	async function createTask(ref: TaskRef, task: NewTask, now: Date): Promise<boolean> {
		return createOnce(abs(taskNotePath(ref)), renderTask(ref, task, now));
	}

	/** Writes the session's worker note and lists it on the task; a session that comes back only refreshes its note. */
	async function seat(request: BindRequest, info: Seat, now: Date): Promise<void> {
		const { ref, role, parent } = request;
		const file = abs(workerNotePath(ref, info.session));
		if (await createOnce(file, renderWorker({ ...info, ref, role, parent, now }))) {
			const line = workerLine({ session: info.session, role, pane: info.pane });
			await edit(abs(taskNotePath(ref)), (text) => renderNote(appendLines(parseNote(text), "Workers", [line])));
		} else {
			await edit(file, (text) => setFrontmatter(text, { role, status: "idle", updated: stamp(now) }));
		}
	}

	async function setWorker(ref: TaskRef, session: string, status: string, terminal?: string): Promise<void> {
		const file = abs(workerNotePath(ref, session));
		if (!existsSync(file)) return;
		const updates: Record<string, string> = { status, updated: stamp(new Date()) };
		if (terminal) updates.terminal = terminal;
		await edit(file, (text) => setFrontmatter(text, updates));
	}

	async function taskLink(ref: TaskRef): Promise<string | undefined> {
		return readFrontmatter((await read(abs(taskNotePath(ref)))) ?? "").link;
	}

	/** The task a "project/slug" names, with the title from its note. */
	async function find(text: string): Promise<{ ref: TaskRef; title: string }> {
		const ref = parseRef(text);
		const note = ref ? await read(abs(taskNotePath(ref))) : undefined;
		if (!ref || note === undefined) throw new Error(`Unknown ogham task "${text}".`);
		return { ref, title: /^# (.+)$/m.exec(note)?.[1] ?? ref.slug };
	}

	async function describe(binding: Binding): Promise<string> {
		const dir = abs(path.join(taskDir(binding.ref), "workers"));
		const names = existsSync(dir) ? (await readdir(dir)).filter((name) => name.endsWith(".md")).sort() : [];
		const workers = await Promise.all(
			names.map(async (name) => `- ${workerSummary(readFrontmatter(await readFile(path.join(dir, name), "utf8")))}`),
		);
		return [`Task ${formatRef(binding.ref)}: ${binding.title} (${binding.role}).`, "Workers:", ...workers].join("\n");
	}

	return { abs, read, save, edit, createOnce, taskRows, writeIndex, createTask, seat, setWorker, taskLink, find, describe };
}
