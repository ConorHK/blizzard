// Wins on disk, and what the side model writes: a task note after a run, topic notes when a task closes. Shared by every agent harness.
import { existsSync } from "node:fs";
import { mkdir, readdir } from "node:fs/promises";
import * as path from "node:path";
import {
	appendTopic,
	applyCuration,
	CURATE_SYSTEM,
	candidateUrls,
	clip,
	curateInput,
	linkText,
	PROMOTE_SYSTEM,
	parseCuration,
	parsePromotion,
	promoteInput,
	relativeLink,
} from "./curate.ts";
import { withLock } from "./lock.ts";
import { appendLines, parseNote, renderNote } from "./note.ts";
import { type Binding, type Store, WINS } from "./store.ts";
import { formatRef, readFrontmatter, setFrontmatter, slugify, stamp, taskNotePath } from "./vault.ts";
import {
	ARTIFACT_KINDS,
	type ArtifactRules,
	artifactsOf,
	legacyWins,
	mergeArtifacts,
	parseWinFile,
	renderWinFile,
	renderWinsIndex,
	urlsIn,
	type Win,
	type WinRecord,
	winFile,
	winsFor,
} from "./wins.ts";

const WINS_DIR = "wins";
const MAX_TRANSCRIPT = 60_000;

/** Sends one prompt to the side model and returns its reply. */
export type Ask = (system: string, input: string) => Promise<string>;

export type Curator = ReturnType<typeof openCurator>;

export function withGuidance(system: string, guidance?: string): string {
	return guidance ? `${system}\n\nWin guidance from the user:\n${guidance}` : system;
}

/** `rules` is read on each use, since a new session can load other settings. */
export function openCurator(store: Store, rules: () => ArtifactRules) {
	const { abs, read, save, edit, createOnce } = store;

	async function recordWin(win: Win, binding: Binding, extra: Partial<WinRecord> = {}): Promise<void> {
		const task = taskNotePath(binding.ref);
		const note = (await read(abs(task))) ?? "";
		const initiative = readFrontmatter(note).initiative || undefined;
		const artifacts = artifactsOf([...urlsIn(note), ...win.evidence], rules());
		const date = stamp(new Date()).slice(0, 10);
		await mkdir(abs(WINS_DIR), { recursive: true });
		for (let n = 1; ; n++) {
			const file = winFile(date, win.title, n);
			const record: WinRecord = { ...win, ...extra, file, date, task, initiative, artifacts };
			if (await createOnce(abs(file), renderWinFile(record, binding.title))) break;
		}
		await writeWins();
	}

	/** Adds the task's newer artifacts to its wins. */
	async function refreshWins(task: string): Promise<void> {
		const urls = urlsIn((await read(abs(task))) ?? "");
		let changed = false;
		for (const record of (await winRecords()).filter((item) => item.task === task)) {
			const merged = mergeArtifacts(record.artifacts, artifactsOf([...urls, ...record.evidence], rules()));
			if (ARTIFACT_KINDS.every((kind) => merged[kind].length === record.artifacts[kind].length)) continue;
			const lists = Object.fromEntries(ARTIFACT_KINDS.filter((kind) => merged[kind].length).map((kind) => [kind, merged[kind]]));
			await edit(abs(record.file), (text) => setFrontmatter(text, lists));
			changed = true;
		}
		if (changed) await writeWins();
	}

	async function winRecords(): Promise<WinRecord[]> {
		const dir = abs(WINS_DIR);
		const names = existsSync(dir) ? (await readdir(dir)).filter((name) => name.endsWith(".md")).sort() : [];
		const records: WinRecord[] = [];
		for (const name of names) {
			const file = path.posix.join(WINS_DIR, name);
			const record = parseWinFile(file, (await read(abs(file))) ?? "");
			if (record) records.push(record);
		}
		return records;
	}

	/** Imports old-format entries, then rebuilds wins.md. */
	async function writeWins(): Promise<void> {
		await withLock(abs(WINS), async () => {
			const legacy = legacyWins((await read(abs(WINS))) ?? "");
			if (legacy.length) await mkdir(abs(WINS_DIR), { recursive: true });
			for (const record of legacy) {
				const note = record.task ? ((await read(abs(record.task))) ?? "") : "";
				const title = /^# (.+)$/m.exec(note)?.[1];
				const initiative = readFrontmatter(note).initiative || undefined;
				const artifacts = artifactsOf([...urlsIn(note), ...record.evidence], rules());
				await createOnce(abs(record.file), renderWinFile({ ...record, initiative, artifacts }, title));
			}
			const records = await winRecords();
			if (records.length || existsSync(abs(WINS))) await save(abs(WINS), renderWinsIndex(records));
		});
	}

	/** Has the side model read one run, then updates the task note from its reply; false when the task has no note. */
	async function curate(binding: Binding, transcript: string, worker: string, ask: Ask): Promise<boolean> {
		const file = abs(taskNotePath(binding.ref));
		const note = await read(file);
		if (!note) return false;
		const wins = winsFor(await winRecords(), taskNotePath(binding.ref));
		const candidates = candidateUrls(transcript, note);
		const reply = await ask(CURATE_SYSTEM, curateInput(note, clip(transcript, MAX_TRANSCRIPT), candidates, wins));
		const update = parseCuration(reply, candidates);
		if (!update) throw new Error("curator reply was not JSON");
		const now = new Date();
		await edit(file, (text) => {
			const current = readFrontmatter(text);
			const fields: Record<string, string> = { updated: stamp(now) };
			// A person confirms done through the close prompt.
			if (current.status !== "done" && update.state === "done") {
				if (!current.resolved) fields.resolved = stamp(now).slice(0, 10);
			} else if (current.status !== "done" && update.state) {
				fields.status = update.state;
				if (current.resolved) fields.resolved = "";
			}
			if (update.initiative && !current.initiative) fields.initiative = update.initiative;
			return setFrontmatter(applyCuration(text, update, now, worker), fields);
		});
		if (update.win) await recordWin(update.win, binding);
		if (update.links.length) await refreshWins(taskNotePath(binding.ref));
		await store.writeIndex();
		return true;
	}

	async function topicList(): Promise<string> {
		const dir = abs("topics");
		const lines: string[] = [];
		for (const name of existsSync(dir) ? (await readdir(dir)).filter((n) => n.endsWith(".md")).sort() : []) {
			const text = (await read(path.join(dir, name))) ?? "";
			const summary = parseNote(text).head.split("\n").find((line) => line && !/^(#|---|[\w-]+: )/.test(line));
			lines.push(`${name.slice(0, -3)}: ${/^# (.+)$/m.exec(text)?.[1] ?? name}${summary ? ` (${summary})` : ""}`);
		}
		return lines.join("\n");
	}

	/** Moves the task's durable knowledge into topic notes and records its win; returns what it wrote. */
	async function promote(binding: Binding, worker: string, ask: Ask): Promise<string[]> {
		const file = taskNotePath(binding.ref);
		const note = (await read(abs(file))) ?? "";
		const wins = winsFor(await winRecords(), file);
		const reply = await ask(PROMOTE_SYSTEM, promoteInput(clip(note, MAX_TRANSCRIPT), await topicList(), wins));
		const promotion = parsePromotion(reply);
		if (!promotion) throw new Error("promotion reply was not JSON");
		const now = new Date();
		const names: string[] = [];
		for (const topic of promotion.topics) {
			const slug = slugify(topic.slug);
			const topicFile = path.posix.join("topics", `${slug}.md`);
			const link = `[${linkText(binding.title)}](${relativeLink(topicFile, file)})`;
			await mkdir(abs("topics"), { recursive: true });
			await withLock(abs(topicFile), async () => {
				await save(abs(topicFile), appendTopic(await read(abs(topicFile)), topic, now, link));
			});
			names.push(slug);
		}
		if (promotion.win) await recordWin(promotion.win, binding);
		if (names.length || promotion.win) {
			const lines = names.length ? [`- ${stamp(now).replace("T", " ")} ${worker} topics: ${names.join(", ")}`] : [];
			if (promotion.win) lines.push(`- ${stamp(now).replace("T", " ")} ${worker} win: ${promotion.win.title}`);
			await edit(abs(file), (text) => renderNote(appendLines(parseNote(text), "Log", lines)));
		}
		return [...names.map((name) => `topics/${name}.md`), ...(promotion.win ? [WINS_DIR] : [])];
	}

	/** Promotes knowledge and marks the task done; a failed promotion still closes it. */
	async function close(binding: Binding, worker: string, ask: Ask): Promise<string> {
		let promoted: string[] = [];
		let failure = "";
		try {
			promoted = await promote(binding, worker, ask);
		} catch (error) {
			failure = ` Promotion failed: ${(error as Error).message}.`;
		}
		const now = stamp(new Date());
		await edit(abs(taskNotePath(binding.ref)), (text) => setFrontmatter(text, { status: "done", closed: now, updated: now }));
		await refreshWins(taskNotePath(binding.ref));
		await store.writeIndex();
		const moved = promoted.length ? ` Wrote ${promoted.join(", ")}.` : "";
		return `Closed ${formatRef(binding.ref)}.${moved}${failure}`;
	}

	return { recordWin, refreshWins, winRecords, writeWins, curate, close };
}
