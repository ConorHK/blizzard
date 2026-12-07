import assert from "node:assert/strict";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, statSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import * as path from "node:path";
import { test } from "node:test";
import { labeller } from "./ogham/label.ts";
import {
	findUrl,
	linkSlug,
	newRef,
	parseRef,
	projectFor,
	readFrontmatter,
	readList,
	refFromNote,
	renderTask,
	renderWorker,
	setFrontmatter,
	slugify,
	titlePrompt,
	taskNotePath,
	workerLine,
	workerNotePath,
	workerSummary,
	yamlValue,
} from "./ogham/vault.ts";
import {
	appendTopic,
	applyCuration,
	candidateUrls,
	clip,
	firstOpen,
	parseCuration,
	parsePromotion,
	renderIndex,
	scrubUrl,
	taskChoices,
	withoutBookkeeping,
} from "./ogham/curate.ts";
import {
	addDays,
	addMeasured,
	artifactCounts,
	artifactsOf,
	closeDue,
	compileRules,
	impactDue,
	legacyWins,
	mergeArtifacts,
	noArtifacts,
	parseMeasure,
	parseWinFile,
	renderWinFile,
	renderWinsIndex,
	winFile,
	winsFor,
} from "./ogham/wins.ts";
import { openCurator, withGuidance } from "./ogham/curator.ts";
import { parseHits } from "./ogham/knowledge.ts";
import { withLock } from "./ogham/lock.ts";
import { appendLines, getSection, knownSections, parseNote, renderNote, setSection } from "./ogham/note.ts";
import { filterItems, type PickItem, type Picked, pick } from "./ogham/picker.ts";
import { parseSource, sourceSlug, sourceTitle, untracked } from "./ogham/source.ts";
import { openStore } from "./ogham/store.ts";
import { FORM_SOURCE, MAX_OPTIONS, remoteForm } from "./ogham/remote.ts";
import { getKeybindings, visibleWidth } from "@earendil-works/pi-tui";

const now = new Date(2026, 9, 20, 14, 5);
const ref = { project: "blizzard", slug: "fix-sync" };

test("slugs and refs", () => {
	assert.equal(slugify("  Fix the Sync, again! "), "fix-the-sync-again");
	assert.equal(slugify("!!!"), "task");
	assert.equal(slugify("a".repeat(80)).length, 60);
	assert.deepEqual(parseRef("DotFiles/Fix Sync"), { project: "dotfiles", slug: "fix-sync" });
	assert.equal(parseRef("no-slash"), undefined);
	assert.equal(parseRef("a/b/c"), undefined);
	assert.equal(taskNotePath(ref), "projects/blizzard/fix-sync/fix-sync.md");
	assert.equal(workerNotePath(ref, "01a15dd2-70e3"), "projects/blizzard/fix-sync/workers/01a15dd2.md");
});

test("project is the repo root name", () => {
	const root = mkdtempSync(path.join(tmpdir(), "ogham-"));
	const repo = path.join(root, "My Repo");
	mkdirSync(path.join(repo, ".jj"), { recursive: true });
	mkdirSync(path.join(repo, "src", "deep"), { recursive: true });
	assert.equal(projectFor(path.join(repo, "src", "deep")), "my-repo");
	const loose = path.join(root, "loose");
	mkdirSync(loose);
	assert.equal(projectFor(loose), "loose");
});

test("yaml values stay typed or get quoted", () => {
	assert.equal(yamlValue("active"), "active");
	assert.equal(yamlValue("2026-10-20T14:05"), "2026-10-20T14:05");
	assert.equal(yamlValue("[[fix-sync]]"), '"[[fix-sync]]"');
	assert.equal(yamlValue("w2:p1P"), '"w2:p1P"');
	assert.equal(yamlValue("true"), '"true"');
});

test("frontmatter updates keep the body", () => {
	const note = renderWorker({ ref, role: "worker", session: "01a15dd2-70e3", cwd: "/repo", pane: "w2:p1P", now });
	assert.match(note, /^---\ntype: worker\ntask: blizzard\/fix-sync\n/);
	assert.doesNotMatch(note, /terminal:/);
	const updated = setFrontmatter(note, { status: "working", extra: "x y" });
	assert.match(updated, /\nstatus: working\n/);
	assert.match(updated, /\nextra: "x y"\n---\n/);
	assert.match(updated, /---\n# 01a15dd2\n$/);
	assert.equal(setFrontmatter("body\n", { a: "b" }), "---\na: b\n---\nbody\n");
});

test("task note ends with the workers list", () => {
	const note = renderTask(ref, { title: "Fix sync", goal: "Make it work" }, now);
	assert.match(note, /^---\ntype: task\nproject: blizzard\nstatus: active\ncreated: 2026-10-20T14:05\n---\n# Fix sync\n/);
	assert.match(note, /## Goal\n\nMake it work\n\n## Status\n\n## Next\n\n## Log\n\n## Workers\n$/);
	assert.equal(
		workerLine({ session: "01a15dd2-70e3", role: "worker", pane: "w2:p1P" }),
		"- [01a15dd2](workers/01a15dd2.md) worker, pane w2:p1P",
	);
	assert.equal(workerLine({ session: "01a15dd2-70e3", role: "orchestrator" }), "- [01a15dd2](workers/01a15dd2.md) orchestrator");
});

test("tasks from links keep the URL", () => {
	const url = "https://tickets.example.com/issues/ABC-123";
	const note = renderTask(ref, { title: "ABC-123: Sync breaks", link: url }, now);
	assert.match(note, /\nlink: "https:\/\/tickets\.example\.com\/issues\/ABC-123"\n/);
	assert.match(note, /# ABC-123: Sync breaks\n\nhttps:\/\/tickets\.example\.com\/issues\/ABC-123\n\n## Goal/);
	assert.equal(slugify("ABC-123: Sync breaks"), "abc-123-sync-breaks");

	assert.equal(findUrl(`${url} the sync`), url);
	assert.equal(findUrl("fix the sync"), undefined);
	assert.equal(findUrl(`(see ${url}).`), url);
	assert.equal(findUrl("https://en.wikipedia.org/wiki/Ogham_(script)"), "https://en.wikipedia.org/wiki/Ogham_(script)");
	assert.match(titlePrompt(url), /ogham_task with title "<ID>: <title>" and link "https:\/\/tickets\.example\.com\/issues\/ABC-123"/);

	assert.equal(linkSlug(url), "abc-123");
	assert.equal(linkSlug("https://help.example.com/tickets/PRB12345/comments"), "prb12345");
	assert.equal(linkSlug("https://example.com/docs/intro"), undefined);
	assert.equal(linkSlug("not a url"), undefined);
	assert.equal(linkSlug("https://review.example.com/changes/RV-1001/patchsets/1#/diff"), "rv-1001");
	assert.equal(linkSlug("https://review.example.com/changes/RV-1002/patchsets/1"), "rv-1002");
	assert.equal(linkSlug("https://help.example.com/tickets/INC48213/comments"), "inc48213");
	assert.equal(linkSlug("https://github.com/ConorHK/blizzard/pull/42/commits/9e909e9"), "blizzard-pull-42");
	assert.equal(linkSlug("https://github.com/ConorHK/other/pull/42/files"), "other-pull-42");
	assert.equal(linkSlug("https://docs.example.com/api/v2/guide"), undefined);
	assert.equal(linkSlug("https://jira.example.com/api/v2/issues/ABC-123"), "abc-123");
	assert.equal(linkSlug("https://github.com/web3/repo/pull/9"), "repo-pull-9");
	assert.equal(linkSlug("https://s3.example.com/k8/s3/ACME-42"), "acme-42");
	assert.equal(linkSlug("https://review.example.com/projects/Lib-2/changes/RV-42"), "rv-42");
	assert.equal(linkSlug("https://example.com/%E0%A4%A"), undefined);
});

test("worker summaries read back the frontmatter", () => {
	const note = renderWorker({ ref, role: "orchestrator", session: "01a15dd2-70e3", cwd: "/r", pane: "w2:p1P", terminal: "t7", now });
	const fields = readFrontmatter(setFrontmatter(note, { status: "working" }));
	assert.equal(fields.pane, "w2:p1P");
	assert.equal(workerSummary(fields), "01a15dd2 orchestrator working pane w2:p1P terminal t7 updated 2026-10-20T14:05");
	assert.deepEqual(readFrontmatter("no frontmatter"), {});
	assert.deepEqual(readFrontmatter('---\ntitle: "unterminated\nstatus: active\n---\n'), { title: '"unterminated', status: "active" });
});

test("sections parse, insert in order, and round trip", () => {
	const text = renderTask(ref, { title: "Fix sync", link: "https://x.example/A-1" }, now);
	const note = parseNote(text);
	assert.deepEqual(
		note.sections.map((section) => section.name),
		["Goal", "Status", "Next", "Log", "Workers"],
	);
	assert.equal(renderNote(note), text);
	const added = setSection(setSection(note, "Findings", "- f"), "Links", "- l");
	assert.deepEqual(
		added.sections.map((section) => section.name),
		["Goal", "Status", "Next", "Findings", "Links", "Log", "Workers"],
	);
	const custom = setSection(parseNote("# T\n\n## Mine\n\nkeep\n"), "Status", "s");
	assert.equal(renderNote(custom), "# T\n\n## Mine\n\nkeep\n\n## Status\n\ns\n");
	assert.equal(getSection(appendLines(added, "Workers", ["- w1", "- w2"]), "Workers"), "- w1\n- w2");
});

test("curator replies parse defensively", () => {
	const reply = `Sure:\n\`\`\`json\n{"status": "Two reviews posted.", "next": ["Merge RV-1", 3], "decisions": ["Split it"],
	"findings": [], "links": [{"url": "https://review.example/1", "label": "review 1"}, {"bad": 1}, {"url": "https://evil.example/x"}], "log": "posted\nboth",
	"state": "review", "win": {"title": "t", "impact": ""}}\n\`\`\``;
	const update = parseCuration(reply, ["https://review.example/1"]);
	assert.ok(update);
	assert.deepEqual(update.next, ["Merge RV-1"]);
	assert.deepEqual(update.links, [{ url: "https://review.example/1", label: "review 1" }]);
	assert.equal(update.log, "posted both");
	assert.equal(update.state, "review");
	assert.equal(update.win, undefined);
	assert.equal(parseCuration("no json here", []), undefined);
	assert.equal(parseCuration('{"state": "finished"}', [])?.state, undefined);

	const signed = "https://bucket.example/log.txt?X-Amz-Signature=abc&X-Amz-Credential=def";
	const scrubbed = parseCuration(
		`{"findings": ["Log at ${signed}"], "links": [{"url": "${signed}", "label": "log"}]}`,
		candidateUrls(`fetched ${signed}`, ""),
	);
	assert.deepEqual(scrubbed?.findings, ["Log at https://bucket.example/log.txt"]);
	assert.deepEqual(scrubbed?.links, [{ url: "https://bucket.example/log.txt", label: "log" }]);
});

test("curation rewrites status and next, appends the rest", () => {
	const before = renderNote(
		appendLines(parseNote(renderTask(ref, { title: "Fix sync" }, now)), "Workers", ["- [01a15dd2](workers/01a15dd2.md) worker"]),
	);
	const once = applyCuration(
		before,
		{
			status: "Sync fixed locally.",
			next: ["Post review"],
			decisions: ["Use flock"],
			findings: ["Activation PATH has no ssh (ogham.sh)"],
			links: [{ url: "https://review.example/1", label: "review 1" }],
			log: "fixed sync",
			win: { title: "Sync ships", summary: "", impact: "Notes reach the hub", evidence: [] },
		},
		now,
		"01a15dd2",
	);
	const twice = applyCuration(
		once,
		{
			status: "review posted.",
			next: [],
			decisions: [],
			findings: [],
			links: [
				{ url: "https://review.example/1", label: "dup" },
				{ url: "https://review.example/2", label: "review [2]" },
			],
		},
		now,
		"01a15dd2",
	);
	const note = parseNote(twice);
	assert.equal(getSection(note, "Status"), "review posted.");
	assert.equal(getSection(note, "Next"), "");
	assert.equal(getSection(note, "Decisions"), "- 2026-10-20 Use flock");
	assert.equal(getSection(note, "Links"), "- [review 1](https://review.example/1)\n- [review \\[2\\]](https://review.example/2)");
	assert.equal(getSection(note, "Log"), "- 2026-10-20 14:05 01a15dd2 fixed sync\n- 2026-10-20 14:05 01a15dd2 win: Sync ships");
	assert.equal(note.sections.at(-1)?.name, "Workers");
	assert.equal(firstOpen(once), "Post review");
});

test("urls, clipping, and zg hits", () => {
	const text = 'see https://review.example/1, and (https://t.example/A-2). "https://review.example/1"';
	assert.deepEqual(candidateUrls(text, ""), ["https://review.example/1", "https://t.example/A-2"]);
	assert.deepEqual(candidateUrls(text, "https://review.example/1"), ["https://t.example/A-2"]);
	assert.equal(scrubUrl("https://a.example/cb#access_token=t&state=s"), "https://a.example/cb");
	assert.equal(scrubUrl("https://a.example/p?api_key=k"), "https://a.example/p");
	assert.equal(scrubUrl("https://a.example/p?region=us-east-1#logsV2:log-groups"), "https://a.example/p?region=us-east-1#logsV2:log-groups");
	const clipped = clip("a".repeat(100) + "z".repeat(100), 40);
	assert.ok(clipped.startsWith("a".repeat(10)) && clipped.endsWith("z".repeat(30)));
	assert.equal(clip("short", 40), "short");
	const output = `query groups (1):\nhits: 2\n\n#1 matchedBy=fts+vector topics/reset.md:8-11\nheading: 2026-10-20\nsource:\n8\t## 2026-10-20\n9\t\n10\t- NHS check runs before the wipe\n\n#2 matchedBy=vector topics/reset.md:2-3\nheading: type: topic\nsource:\n2\ttype: topic\n3\t---\n`;
	assert.deepEqual(parseHits(output), [
		{ file: "topics/reset.md", lines: "8-11", text: "## 2026-10-20\n\n- NHS check runs before the wipe" },
	]);
});

test("wins, topics, and the index", () => {
	const topic = { slug: "sync", title: "Sync", summary: "How notes sync.", entries: ["flock guards runs"] };
	const created = appendTopic(undefined, topic, now, "[A-1](../projects/blizzard/a-1/a-1.md)");
	assert.equal(created, "---\ntype: topic\n---\n# Sync\n\nHow notes sync.\n\n## 2026-10-20\n\n- flock guards runs ([A-1](../projects/blizzard/a-1/a-1.md))\n");
	const same = appendTopic(created, { ...topic, entries: ["second"] }, now, "[A-1](x)");
	assert.match(same, /flock guards runs .*\n- second \(\[A-1\]\(x\)\)\n$/);
	const later = appendTopic(same, { ...topic, entries: ["third"] }, new Date(2026, 9, 22, 9, 0), "[A-1](x)");
	assert.match(later, /\n\n## 2026-10-22\n\n- third/);

	assert.deepEqual(parsePromotion('{"topics": [{"slug": "s", "title": "S", "entries": []}, {"slug": "t", "title": "T", "entries": ["e"]}]}'), {
		topics: [{ slug: "t", title: "T", summary: undefined, entries: ["e"] }],
		win: undefined,
	});

	const rows = [
		{ project: "b", file: "projects/b/x/x.md", title: "X [old]", status: "done", updated: "2026-10-19T10:00", next: "stale" },
		{ project: "b", file: "projects/b/y/y.md", title: "Y", status: "review", updated: "2026-10-20T10:00", next: "Merge" },
		{ project: "a", file: "projects/a/z/z.md", title: "Z", status: "active", updated: "2026-10-18T10:00" },
	];
	const index = renderIndex(rows, true);
	assert.equal(
		index,
		"# Tasks\n\n## a\n\n- [Z](projects/a/z/z.md) active, 2026-10-18T10:00\n\n## b\n\n- [Y](projects/b/y/y.md) review, 2026-10-20T10:00. Next: Merge\n\n## Done\n\n- [X \\[old\\]](projects/b/x/x.md) done, 2026-10-19T10:00\n\nWins: [wins.md](wins.md)\n",
	);
	assert.doesNotMatch(renderIndex(rows, false), /wins\.md/);
	assert.match(renderIndex(rows, false), /done, 2026-10-19T10:00\n$/);

	const twin = { project: "a", file: "projects/a/z2/z2.md", title: "Z", status: "blocked", updated: "2026-10-17T10:00" };
	assert.deepEqual(taskChoices([...rows, twin], 3), [
		{ label: "b: Y", ref: "b/y" },
		{ label: "a: Z", ref: "a/z" },
		{ label: "a: Z (a/z2)", ref: "a/z2" },
	]);
	assert.equal(taskChoices(rows, 1).length, 1);
	const long = taskChoices([{ ...twin, title: "t".repeat(80) }], 7)[0].label;
	assert.equal(long, `a: ${"t".repeat(69)}...`);
});

test("transcripts drop ogham bookkeeping", () => {
	const messages = [
		{ role: "user", content: [{ type: "text", text: titlePrompt("https://t.example/A-1") }] },
		{ role: "assistant", content: [{ type: "text", text: "Binding." }, { type: "toolCall", name: "ogham_task" }] },
		{ role: "toolResult", toolName: "ogham_task", content: [{ type: "text", text: "Workers join with OGHAM_TASK=x" }] },
		{ role: "assistant", content: [{ type: "toolCall", name: "ogham_task" }] },
		{ role: "user", content: "fix the bug" },
		{ role: "assistant", content: [{ type: "toolCall", name: "bash" }] },
		{ role: "toolResult", toolName: "bash", content: [{ type: "text", text: "ok" }] },
	];
	assert.deepEqual(withoutBookkeeping(messages), [
		{ role: "assistant", content: [{ type: "text", text: "Binding." }] },
		messages[4],
		messages[5],
		messages[6],
	]);
});

test("locks serialize writers", async () => {
	const order: string[] = [];
	const slow = (name: string) =>
		withLock("ogham-test-lock", async () => {
			order.push(`${name}+`);
			await new Promise((resolve) => setTimeout(resolve, 30));
			order.push(`${name}-`);
		});
	await Promise.all([slow("a"), slow("b")]);
	assert.ok(order.join(",") === "a+,a-,b+,b-" || order.join(",") === "b+,b-,a+,a-", order.join(","));
	assert.equal(statSync(path.join(homedir(), ".cache", "ogham-locks")).mode & 0o777, 0o700);
});

test("curator reports initiative, done, and win fields", () => {
	const reply = `{"state": "done", "initiative": "ACME-9: Pipeline  health", "win": {"title": "Region restored", "impact": "3 hosts serve",
	"category": "Reliability", "role": "boss", "metric": "canary failures per 5 min", "before": "20", "after": "0", "scope": "Region A"}}`;
	const update = parseCuration(reply, []);
	assert.equal(update?.state, "done");
	assert.equal(update?.initiative, "ACME-9: Pipeline health");
	assert.deepEqual(update?.win, {
		title: "Region restored",
		summary: "",
		impact: "3 hosts serve",
		evidence: [],
		category: "reliability",
		role: undefined,
		metric: "canary failures per 5 min",
		before: "20",
		after: "0",
		scope: "Region A",
	});
	assert.equal(parseCuration('{"initiative": "  "}', [])?.initiative, undefined);
});

test("win files round trip and list by initiative", () => {
	const file = winFile("2026-10-30", "Region: restored [3/3]");
	assert.equal(file, "wins/2026-10-30-region-restored-3-3.md");
	assert.equal(winFile("2026-10-30", "Region", 2), "wins/2026-10-30-region-2.md");
	const record = {
		file,
		date: "2026-10-30",
		title: "Region: restored [3/3]",
		summary: "Replacement host serves.",
		impact: "Clears the pipeline blocker",
		evidence: ["https://t.example/T1", "https://p.example/2"],
		task: "projects/svc/acme-1/acme-1.md",
		initiative: "ACME-9: Pipeline health",
		category: "reliability" as const,
		role: "led" as const,
		metric: "canary failures per 5 min",
		before: "20",
		after: "0",
		scope: "",
		artifacts: { ...noArtifacts(), tickets: ["https://t.example/T1"], code: ["https://review.example.com/changes/RV-1", "https://review.example.com/changes/RV-2"] },
	};
	const text = renderWinFile(record, "ACME-1: [SVC] Unblock");
	assert.match(text, /^---\ntype: win\ndate: 2026-10-30\ntask: projects\/svc\/acme-1\/acme-1\.md\ninitiative: "ACME-9: Pipeline health"\n/);
	assert.doesNotMatch(text, /scope:|issues:|docs:/);
	assert.match(text, /\ntickets: \["https:\/\/t\.example\/T1"\]\ncode: \["https:\/\/review\.example\.com\/changes\/RV-1","https:\/\/review\.example\.com\/changes\/RV-2"\]\n---\n/);
	assert.match(text, /\n- Task: \[ACME-1: \\\[SVC\\\] Unblock\]\(\.\.\/projects\/svc\/acme-1\/acme-1\.md\)\n$/);
	assert.deepEqual(parseWinFile(file, text), { ...record, scope: undefined, measured: undefined, result: undefined, impactAfter: undefined });
	assert.equal(parseWinFile("wins/x.md", "---\ntype: task\n---\n# X\n"), undefined);

	const measured = parseWinFile(file, addMeasured(setFrontmatter(text, { measured: "2026-11-14", result: "pages: 5 -> 1" }), "2026-11-14", "pages: 5 -> 1"));
	assert.equal(measured?.measured, "2026-11-14");
	assert.equal(measured?.impact, "Clears the pipeline blocker");

	const other = { ...record, file: "wins/2026-09-01-a.md", date: "2026-09-01", title: "A", initiative: undefined, category: undefined, role: undefined, metric: undefined, after: undefined, result: "faster", artifacts: noArtifacts() };
	const newer = { ...record, file: "wins/2026-11-01-b.md", date: "2026-11-01", title: "B", metric: undefined, after: undefined };
	assert.equal(
		renderWinsIndex([other, record, newer]),
		[
			"# Wins",
			"",
			"<!-- ogham builds this from wins/; edits here are lost. -->",
			"",
			"## ACME-9: Pipeline health",
			"",
			"- 2026-11-01 [B](wins/2026-11-01-b.md): reliability, led. Clears the pipeline blocker (1 ticket, 2 code changes)",
			"- 2026-10-30 [Region: restored \\[3/3\\]](wins/2026-10-30-region-restored-3-3.md): reliability, led. canary failures per 5 min: 20 -> 0 (1 ticket, 2 code changes)",
			"",
			"## No initiative",
			"",
			"- 2026-09-01 [A](wins/2026-09-01-a.md): faster",
			"",
		].join("\n"),
	);
	assert.equal(winsFor([other, record], record.task), "- 2026-09-01 A: Clears the pipeline blocker\n- 2026-10-30 Region: restored [3/3]: Clears the pipeline blocker");
	assert.equal(winsFor([record], "projects/none.md"), "");
});

test("old wins.md entries migrate", () => {
	const old = [
		"# Wins",
		"",
		"## 2026-10-30 Region A slot restored",
		"",
		"Replacement host serves.",
		"",
		"- Impact: Restores capacity to 3 hosts.",
		"- Evidence: https://t.example/INC1002, https://a.example/1001",
		"- Task: [ACME-7: \\[SVC\\] Unblock pipeline](projects/svc/acme-7/acme-7.md)",
		"",
		"## No initiative",
		"",
		"- 2026-09-01 [A](wins/2026-09-01-a.md): faster",
		"",
	].join("\n");
	assert.deepEqual(legacyWins(old), [
		{
			file: "wins/2026-10-30-region-a-slot-restored.md",
			date: "2026-10-30",
			title: "Region A slot restored",
			summary: "Replacement host serves.",
			impact: "Restores capacity to 3 hosts.",
			evidence: ["https://t.example/INC1002", "https://a.example/1001"],
			task: "projects/svc/acme-7/acme-7.md",
			artifacts: noArtifacts(),
		},
	]);
	assert.deepEqual(legacyWins(renderWinsIndex([])), []);
});

test("measures, days, and note paths", () => {
	assert.deepEqual(parseMeasure(" time to deploy: 3 h -> 40 min "), { metric: "time to deploy", before: "3 h", after: "40 min" });
	assert.equal(parseMeasure("about half the pages"), undefined);
	assert.equal(addDays("2026-10-30", 14), "2026-11-13");
	assert.equal(addDays("2026-12-25", 7), "2027-01-01");
	assert.deepEqual(refFromNote("projects/blizzard/acme-1/acme-1.md"), { project: "blizzard", slug: "acme-1" });
	assert.equal(refFromNote("projects/blizzard/acme-1/workers/x.md"), undefined);
});

test("follow-ups ask for impact and closing", () => {
	const today = "2026-11-20";
	const task = (slug: string, status: string, updated: string, more = {}) => ({
		project: "p",
		file: `projects/p/${slug}/${slug}.md`,
		title: slug.toUpperCase(),
		status,
		updated,
		...more,
	});
	const win = (name: string, date: string, more = {}) => ({ file: `wins/${name}.md`, date, title: name, summary: "", impact: "i", evidence: [], ...more });
	const wins = [
		win("old", "2026-10-30", { task: "projects/p/a/a.md" }),
		win("fresh", "2026-11-10"),
		win("measured", "2026-10-01", { measured: "2026-10-20" }),
		win("numbers", "2026-10-01", { metric: "m", after: "1" }),
		win("snoozed", "2026-10-01", { impactAfter: "2026-11-25" }),
		win("never", "2026-10-01", { impactAfter: "never" }),
		win("woke", "2026-10-02", { impactAfter: "2026-11-20" }),
	];
	const tasks = [
		task("a", "done", "2026-10-30T10:00", { closed: "2026-10-30T10:00" }),
		task("b", "review", "2026-11-01T10:00"),
		task("c", "done", "2026-11-15T10:00", { closed: "2026-11-15T10:00" }),
		task("d", "active", "2026-10-01T10:00"),
		task("e", "active", "2026-11-19T10:00", { resolved: "2026-11-19" }),
		task("f", "active", "2026-10-01T10:00", { closeAfter: "2026-12-01" }),
		task("g", "blocked", "2026-11-18T10:00"),
	];
	assert.deepEqual(
		impactDue(wins, tasks, today, 5).map((item) => [item.kind, item.label]),
		[
			["impact-win", "Impact: woke"],
			["impact-win", "Impact: old"],
			["impact-task", "Impact: p: B"],
		],
	);
	assert.equal(impactDue(wins, tasks, today, 1).length, 1);
	assert.deepEqual(
		closeDue(tasks, today, 5).map((item) => [item.kind, item.label, item.file]),
		[
			["close", "Close: p: E", "projects/p/e/e.md"],
			["close", "Close: p: D", "projects/p/d/d.md"],
		],
	);
});

test("artifacts sort URLs by configured rules, then public defaults", () => {
	const { rules, bad } = compileRules({
		tickets: ["^https://help\\.example\\.com/tickets/[A-Z]+\\d+", "^https://changes\\.example\\.com/CHG-\\d+"],
		issues: ["^https://issues\\.example\\.com/issues/[\\w-]+", "^https://tasks\\.example\\.com/tasks/[\\w-]+"],
		code: ["^https://(review\\.example\\.com/changes/RV-\\d+|git\\.example\\.com/[^/]+/commit/[0-9a-f]{7,40})"],
		docs: ["^https://wiki\\.example\\.com/", "("],
	});
	assert.deepEqual(bad, ["("]);
	assert.deepEqual(compileRules({ bugs: ["x"] } as never).bad, ["unknown kind bugs"]);
	const urls = [
		"https://review.example.com/changes/RV-1001/patchsets/1#/diff",
		"https://review.example.com/changes/RV-1001",
		"https://git.example.com/svc/commit/0a09f57660f287d4a837e8ccba14155736b82dc7",
		"https://git.example.com/svc/blob/8cb43fa1cb8d01c4799478772abf30b9422fa39e",
		"https://github.com/ConorHK/blizzard/pull/42/files",
		"https://github.com/ConorHK/blizzard/issues/7",
		"https://help.example.com/tickets/INC1002/comments",
		"https://help.example.com/tickets/PRB1003.",
		"https://changes.example.com/CHG-123456",
		"https://tasks.example.com/tasks/ACME-7",
		"https://issues.example.com/issues/ACME-7",
		"https://issues.example.com/issues/ACME-42",
		"https://wiki.example.com/view/Svc/Runbook/#step",
		"https://docs.google.com/document/d/abc123/edit",
		"https://pipelines.example.com/pipelines/Svc",
	];
	const found = artifactsOf(urls, rules);
	assert.deepEqual(found, {
		tickets: [
			"https://github.com/ConorHK/blizzard/issues/7",
			"https://help.example.com/tickets/INC1002",
			"https://help.example.com/tickets/PRB1003",
			"https://changes.example.com/CHG-123456",
		],
		issues: ["https://tasks.example.com/tasks/ACME-7", "https://issues.example.com/issues/ACME-42"],
		code: [
			"https://review.example.com/changes/RV-1001",
			"https://git.example.com/svc/commit/0a09f57660f287d4a837e8ccba14155736b82dc7",
			"https://github.com/ConorHK/blizzard/pull/42",
		],
		docs: ["https://wiki.example.com/view/Svc/Runbook/", "https://docs.google.com/document/d/abc123/edit"],
	});
	// Without settings only public hosts count.
	assert.deepEqual(artifactsOf(urls), {
		tickets: ["https://github.com/ConorHK/blizzard/issues/7"],
		issues: [],
		code: ["https://github.com/ConorHK/blizzard/pull/42"],
		docs: ["https://docs.google.com/document/d/abc123/edit"],
	});
	const merged = mergeArtifacts(
		{ ...noArtifacts(), code: ["https://review.example.com/changes/RV-1"], issues: ["https://tasks.example.com/tasks/ACME-7"] },
		artifactsOf(["https://review.example.com/changes/RV-1/patchsets/2", "https://help.example.com/tickets/INC9", "https://issues.example.com/issues/ACME-7"], rules),
	);
	assert.deepEqual(merged, {
		tickets: ["https://help.example.com/tickets/INC9"],
		issues: ["https://tasks.example.com/tasks/ACME-7"],
		code: ["https://review.example.com/changes/RV-1"],
		docs: [],
	});
	assert.equal(artifactCounts(found), "4 tickets, 2 issues, 3 code changes, 2 docs");
	// Same number in two repos stays two tickets.
	assert.deepEqual(artifactsOf(["https://github.com/a/x/issues/12", "https://github.com/b/y/issues/12"]).tickets, [
		"https://github.com/a/x/issues/12",
		"https://github.com/b/y/issues/12",
	]);
	assert.equal(artifactCounts(noArtifacts()), "");
	assert.equal(yamlValue(["a", "b c"]), '["a","b c"]');
	assert.deepEqual(readList('["a","b c"]'), ["a", "b c"]);
	assert.deepEqual(readList("[broken"), []);
	assert.deepEqual(readList(undefined), []);
});

test("task sources parse, dedupe, and hide tracked items", () => {
	const items = parseSource(
		JSON.stringify([
			{ id: "ACME-7", title: "  Fix\nsync ", url: "https://tasks.example.com/tasks/ACME-7", updated: "2026-10-29", status: "Open" },
			{ id: "ACME-7", title: "duplicate" },
			{ id: "ACME-8", title: "No link", url: "ftp://x" },
			{ id: "", title: "no id" },
			{ title: "missing id" },
			"junk",
			null,
			{ id: "ACME-9", title: "ACME-9: Has its id" },
		]),
	);
	assert.deepEqual(items, [
		{ id: "ACME-7", title: "Fix sync", url: "https://tasks.example.com/tasks/ACME-7", updated: "2026-10-29", status: "Open" },
		{ id: "ACME-8", title: "No link", url: undefined, updated: undefined, status: undefined },
		{ id: "ACME-9", title: "ACME-9: Has its id", url: undefined, updated: undefined, status: undefined },
	]);
	assert.throws(() => parseSource("not json"), /did not print JSON/);
	assert.throws(() => parseSource('{"id": 1}'), /JSON array/);
	assert.equal(parseSource(JSON.stringify(Array.from({ length: 400 }, (_, n) => ({ id: `A-${n}`, title: "t" })))).length, 300);

	assert.equal(sourceSlug(items[0]), "acme-7");
	assert.equal(sourceSlug(items[1]), "acme-8");
	assert.equal(sourceTitle(items[0]), "ACME-7: Fix sync");
	assert.equal(sourceTitle(items[2]), "ACME-9: Has its id");
	const rows = [{ project: "svc", file: "projects/svc/acme-7/acme-7.md", title: "ACME-7: Fix sync", status: "active", updated: "" }];
	assert.deepEqual(
		untracked(items, rows).map((item) => item.id),
		["ACME-8", "ACME-9"],
	);
});

test("picker filters fuzzily and offers typed text as new", () => {
	const items: PickItem[] = [
		{ value: "a", label: "svc: ACME-7: Fix sync", hint: "active" },
		{ value: "b", label: "ACME-42: Rotate certs", hint: "assigned, Open" },
		{ value: "c", label: "blz: Tidy waybar" },
	];
	assert.deepEqual(filterItems(items, ""), items);
	assert.deepEqual(
		filterItems(items, "acme cert").map((item) => item.value),
		["b"],
	);
	assert.deepEqual(
		filterItems(items, "assigned").map((item) => item.value),
		["b"],
	);
	const newLabel = (text: string) => `New task: ${text}`;
	assert.deepEqual(
		filterItems(items, " zzz ", newLabel).map((item) => item.label),
		["New task: zzz"],
	);
	// A real hit keeps the top; a loose one yields to the new row.
	assert.deepEqual(
		filterItems(items, "fix sync", newLabel).map((item) => item.value),
		["a", "\u0000new"],
	);
	assert.deepEqual(
		filterItems(items, "fxsnc", newLabel).map((item) => item.label),
		["New task: fxsnc", "svc: ACME-7: Fix sync"],
	);
	const done = [{ project: "svc", file: "projects/svc/acme-42/acme-42.md", title: "ACME-42", status: "done", updated: "" }];
	assert.deepEqual(untracked([{ id: "ACME-42", title: "Rotate certs" }], done), []);
});

test("picker component moves, picks, creates, cancels, and updates live", async () => {
	const keys = { enter: "\r", escape: "\x1b", down: "\x1b[B", up: "\x1b[A" };
	const theme = { fg: (_color: string, text: string) => text, bold: (text: string) => text };
	const open = (items: PickItem[], options: Parameters<typeof pick>[3] = {}) => {
		let component: { render(width: number): string[]; handleInput(data: string): void } | undefined;
		let renders = 0;
		const result = pick(
			{
				ui: {
					custom: (factory: Function) =>
						new Promise((resolve) => {
							component = factory({ requestRender: () => renders++ }, theme, getKeybindings(), resolve);
						}),
				},
			} as never,
			"Pick one",
			items,
			options,
		);
		const type = (text: string) => {
			for (const char of text) component!.handleInput(char);
		};
		return { result, component: () => component!, type, renders: () => renders };
	};
	const items: PickItem[] = [
		{ value: "a", label: "svc: ACME-7: Fix sync" },
		{ value: "b", label: "ACME-42: Rotate certs", hint: "assigned" },
		{ value: "c", label: "blz: Tidy waybar" },
	];

	const first = open(items);
	first.component().handleInput(keys.down);
	first.component().handleInput(keys.down);
	first.component().handleInput(keys.up);
	first.component().handleInput(keys.enter);
	assert.deepEqual(await first.result, { value: "b" } satisfies Picked);

	const typed = open(items, { newLabel: (text) => `New task: ${text}` });
	typed.type("waybar");
	const lines = typed.component().render(30);
	assert.ok(lines.every((line) => visibleWidth(line) <= 30), JSON.stringify(lines));
	assert.ok(lines.some((line) => line.startsWith("> blz: Tidy waybar")), JSON.stringify(lines));
	typed.component().handleInput(keys.enter);
	assert.deepEqual(await typed.result, { value: "c" });

	const fresh = open(items, { newLabel: (text) => `New task: ${text}` });
	fresh.type("Write the runbook");
	fresh.component().handleInput(keys.enter);
	assert.deepEqual(await fresh.result, { text: "Write the runbook" });

	const tabbed = open(items, { newLabel: (text) => `New task: ${text}` });
	tabbed.type("sync");
	assert.ok(tabbed.component().render(80)[2].startsWith("> svc: ACME-7: Fix sync"));
	tabbed.component().handleInput("\t");
	assert.ok(tabbed.component().render(80).some((line) => line.startsWith("> New task: sync")));
	tabbed.component().handleInput(keys.enter);
	assert.deepEqual(await tabbed.result, { text: "sync" });

	const cancelled = open(items);
	cancelled.component().handleInput(keys.escape);
	assert.equal(await cancelled.result, undefined);

	const empty = open(items);
	empty.type("qqqq");
	assert.ok(empty.component().render(80).some((line) => line.includes("No matches")));
	empty.component().handleInput(keys.enter);
	empty.component().handleInput(keys.escape);
	assert.equal(await empty.result, undefined);

	let setItems: (next: PickItem[]) => void = () => {};
	const live = open(items, { onOpen: (set) => (setItems = set) });
	live.type("rotate");
	setItems([...items, { value: "d", label: "ACME-43: Rotate keys", hint: "assigned" }]);
	assert.ok(live.renders() > 0);
	assert.ok(live.component().render(80).some((line) => line.includes("ACME-43: Rotate keys")));
	live.component().handleInput(keys.down);
	live.component().handleInput(keys.enter);
	assert.deepEqual(await live.result, { value: "d" });

	const remote = open(items, { onFinish: (finish) => finish({ value: "c" }) });
	assert.deepEqual(await remote.result, { value: "c" });
});

test("remote form mirrors the picker for Ovis Chat", () => {
	const STARTED = "@eko24ive/pi-ask:started";
	const SUBMIT = "@eko24ive/pi-ask:submit";
	const RESULT = "@eko24ive/pi-ask:submit-result";
	const COMPLETED = "@eko24ive/pi-ask:completed";
	const emitted: { channel: string; data: any }[] = [];
	const handlers = new Map<string, Set<(data: unknown) => void>>();
	const events = {
		emit(channel: string, data: unknown) {
			emitted.push({ channel, data });
			for (const handler of handlers.get(channel) ?? []) handler(data);
		},
		on(channel: string, handler: (data: unknown) => void) {
			const set = handlers.get(channel) ?? new Set();
			handlers.set(channel, set.add(handler));
			return () => void set.delete(handler);
		},
	};
	const last = (channel: string) => emitted.filter((event) => event.channel === channel).at(-1)?.data;
	const result = (requestId: string) => emitted.find((event) => event.channel === RESULT && event.data.requestId === requestId)?.data;
	const submit = (requestId: string, flowId: string, answers: unknown, kind = "answer") =>
		events.emit(SUBMIT, { version: 1, requestId, flowId, response: { kind, answers } });
	const many: PickItem[] = Array.from({ length: 60 }, (_, i) => ({ value: `task:${i}`, label: `Task ${i}`, ...(i ? {} : { hint: "assigned" }) }));

	const picks: (Picked | undefined)[] = [];
	const form = remoteForm(events, "Pick", many, (picked) => picks.push(picked));
	const started = last(STARTED);
	assert.equal(started.source, FORM_SOURCE);
	assert.equal(started.toolCallId, undefined);
	assert.equal(started.questions[0].options.length, MAX_OPTIONS);
	assert.deepEqual(started.questions[0].options[0], { value: "task:0", label: "Task 0", description: "assigned" });

	submit("elsewhere", "another-flow", { task: { values: ["task:1"] } });
	assert.equal(result("elsewhere"), undefined);
	submit("gone", started.flowId, { task: { values: ["task:55"] } });
	assert.equal(result("gone").ok, false);
	form.update([{ value: "task:55", label: "Task 55" }]);
	assert.deepEqual(last(STARTED).questions[0].options, [{ value: "task:55", label: "Task 55" }]);
	submit("typed", started.flowId, { task: { customText: " Write the runbook " } });
	assert.equal(result("typed").ok, true);
	assert.deepEqual(picks, [{ text: "Write the runbook" }]);
	assert.equal(last(COMPLETED).flowId, started.flowId);
	submit("late", started.flowId, { task: { values: ["task:55"] } });
	assert.equal(result("late"), undefined);
	form.close();
	assert.equal(emitted.filter((event) => event.channel === COMPLETED).length, 1);

	const more: (Picked | undefined)[] = [];
	remoteForm(events, "Pick", many, (picked) => more.push(picked));
	submit("pick", last(STARTED).flowId, { task: { values: ["task:2"] } });
	remoteForm(events, "Pick", many, (picked) => more.push(picked));
	submit("skip", last(STARTED).flowId, {});
	remoteForm(events, "Pick", many, (picked) => more.push(picked));
	submit("cancel", last(STARTED).flowId, undefined, "cancel");
	assert.deepEqual(more, [{ value: "task:2" }, undefined, undefined]);
});

test("link label: a later clear wins over a slow earlier set", async () => {
	const written: string[][] = [];
	const delays = [30, 0, 0];
	const write = labeller(async (values) => {
		await new Promise((resolve) => setTimeout(resolve, delays.shift() ?? 0));
		written.push(values);
	});
	// Bound to ticket A, then a resumed session that binds nothing clears it.
	void write({ link: "https://t.corp.amazon.com/A-1", title: "A-1: Release stale dom0" });
	await write(undefined);
	assert.deepEqual(written, [
		["ogham.link=https://t.corp.amazon.com/A-1", "ogham.title=A-1: Release stale dom0"],
		["ogham.link=", "ogham.title="],
	]);
	// A link the header would not open clears both, title included.
	await write({ link: "file:///etc/passwd", title: "x" });
	assert.deepEqual(written.at(-1), ["ogham.link=", "ogham.title="]);
});

test("link label: a failed write does not stop later ones", async () => {
	const written: string[][] = [];
	let first = true;
	const write = labeller(async (values) => {
		if (first) {
			first = false;
			throw new Error("hc not running");
		}
		written.push(values);
	});
	await write({ link: "https://t.corp.amazon.com/A-1", title: "A" });
	await write({ link: "https://t.corp.amazon.com/B-2", title: "B-2:  two\nlines" });
	assert.deepEqual(written, [["ogham.link=https://t.corp.amazon.com/B-2", "ogham.title=B-2: two lines"]]);
});

test("new tasks are named after the ticket, else the title", () => {
	const cwd = mkdtempSync(path.join(tmpdir(), "ogham-"));
	const task = { title: "Fix sync", link: "https://example.com/issues/ACME-42" };
	assert.deepEqual(newRef(task, cwd, "Blizzard"), { project: "blizzard", slug: "acme-42" });
	assert.deepEqual(newRef({ title: "Fix sync" }, cwd, "blizzard"), ref);
	assert.equal(newRef(task, cwd, "blizzard", "by-hand").slug, "by-hand");
	assert.equal(newRef(task, cwd).project, path.basename(cwd).toLowerCase());
});

test("known sections skip empty ones and the log", () => {
	const note = parseNote("# T\n\n## Goal\n\nShip it\n\n## Status\n\n## Next\n\n- [ ] one\n\n## Log\n\n- x\n");
	assert.equal(knownSections(note), "## Goal\nShip it\n\n## Next\n- [ ] one");
	assert.equal(knownSections(parseNote("# T\n")), "");
});

test("store seats a session on a task and brings it back", async () => {
	const store = openStore(mkdtempSync(path.join(tmpdir(), "ogham-vault-")));
	const session = "01a15dd2-70e3";
	const request = { ref, title: "Fix sync", role: "worker" as const, link: "https://example.com/issues/ACME-42", parent: "t9" };
	const seat = { session, cwd: "/repo", pane: "w2:p1P", terminal: "t3" };
	const noteText = () => readFileSync(store.abs(taskNotePath(ref)), "utf8");
	const worker = () => readFrontmatter(readFileSync(store.abs(workerNotePath(ref, session)), "utf8"));

	assert.equal(await store.createTask(ref, request, now), true);
	assert.equal(await store.createTask(ref, { title: "Other title" }, now), false);
	await store.seat(request, seat, now);
	assert.match(noteText(), /^# Fix sync$/m);
	assert.match(noteText(), /## Workers\n\n- \[01a15dd2\]\(workers\/01a15dd2\.md\) worker, pane w2:p1P\n$/);
	assert.equal(await store.taskLink(ref), request.link);
	assert.deepEqual(await store.find("Blizzard/fix-sync"), { ref, title: "Fix sync" });
	await assert.rejects(store.find("blizzard/missing"), /Unknown ogham task "blizzard\/missing"/);
	await assert.rejects(store.find("no-slash"), /Unknown ogham task/);

	await store.setWorker(ref, session, "working", "t4");
	assert.deepEqual([worker().status, worker().terminal, worker().parent], ["working", "t4", "t9"]);
	// A session with no note on the task is not given one.
	await store.setWorker(ref, "ffffffff-0000", "working");
	assert.equal(existsSync(store.abs(workerNotePath(ref, "ffffffff-0000"))), false);

	await store.seat({ ...request, role: "orchestrator" }, seat, now);
	assert.deepEqual([worker().status, worker().role], ["idle", "orchestrator"]);
	assert.equal(noteText().match(/\[01a15dd2\]/g)?.length, 1);
	assert.equal(
		await store.describe({ ref, title: "Fix sync", role: "orchestrator" }),
		"Task blizzard/fix-sync: Fix sync (orchestrator).\nWorkers:\n- 01a15dd2 orchestrator idle pane w2:p1P terminal t4 updated 2026-10-20T14:05",
	);

	await store.writeIndex();
	assert.match(readFileSync(store.abs("index.md"), "utf8"), /Fix sync/);
	const rows = await store.taskRows();
	assert.deepEqual(
		rows.map((row) => [row.file, row.status, row.title]),
		[["projects/blizzard/fix-sync/fix-sync.md", "active", "Fix sync"]],
	);
});

test("locks wait and go stale by the times given", async () => {
	let release = () => {};
	const held = withLock("slow", () => new Promise<void>((resolve) => (release = resolve)));
	await new Promise((resolve) => setTimeout(resolve, 20));
	await assert.rejects(withLock("slow", async () => 1, { waitMs: 60 }), /lock busy for slow/);
	assert.equal(await withLock("slow", async () => 2, { staleMs: 10 }), 2);
	release();
	await held;
});

test("curator writes the side model's reply to the note and records the win", async () => {
	const store = openStore(mkdtempSync(path.join(tmpdir(), "ogham-vault-")));
	const { rules } = compileRules({ tickets: ["^https://example\\.com/issues/[A-Z]+-\\d+"] });
	const curator = openCurator(store, () => rules);
	const binding = { ref, title: "Fix sync", role: "worker" as const };
	const asked: string[][] = [];
	const reply = (curation: object) => async (system: string, input: string) => {
		asked.push([system, input]);
		return JSON.stringify(curation);
	};
	const fields = () => readFrontmatter(readFileSync(store.abs(taskNotePath(ref)), "utf8"));
	const curation = {
		status: "Merged.",
		next: [],
		decisions: [],
		findings: [],
		links: [],
		log: "merged",
		state: "done",
		initiative: "ACME-1: Reliability",
		win: { title: "Sync fixed", summary: "No overlaps", impact: "Notes stay in sync", evidence: [] },
	};

	assert.equal(await curator.curate(binding, "[User]: hi", "01a15dd2", reply(curation)), false);
	assert.equal(asked.length, 0);

	await store.createTask(ref, { title: "Fix sync", link: "https://example.com/issues/ACME-42" }, now);
	const run = "[User]: merge it, then see https://example.com/issues/ACME-43";
	assert.equal(await curator.curate(binding, run, "01a15dd2", reply(curation)), true);
	assert.match(asked[0][0], /^You keep a task note current/);
	assert.match(asked[0][1], /<candidate_urls>\nhttps:\/\/example\.com\/issues\/ACME-43\n<\/candidate_urls>\n\n<transcript>\n\[User\]: merge it/);
	// A person confirms done, so the model's "done" only marks the task resolved.
	assert.deepEqual([fields().status, fields().initiative, /^\d{4}-\d\d-\d\d$/.test(fields().resolved)], ["active", "ACME-1: Reliability", true]);
	const [win] = await curator.winRecords();
	assert.deepEqual(
		[win.title, win.task, win.initiative, win.artifacts.tickets],
		["Sync fixed", "projects/blizzard/fix-sync/fix-sync.md", "ACME-1: Reliability", ["https://example.com/issues/ACME-42"]],
	);
	assert.match(readFileSync(store.abs("wins.md"), "utf8"), /Sync fixed/);
	assert.match(readFileSync(store.abs("index.md"), "utf8"), /Fix sync/);

	// A link a later run adds reaches the win's artifacts, and work in progress clears resolved.
	const link = { url: "https://example.com/issues/ACME-43", label: "follow-up" };
	await curator.curate(binding, run, "01a15dd2", reply({ ...curation, state: "active", win: null, links: [link] }));
	assert.deepEqual((await curator.winRecords())[0].artifacts.tickets, ["https://example.com/issues/ACME-42", link.url]);
	assert.deepEqual([fields().status, fields().resolved], ["active", ""]);

	await assert.rejects(curator.curate(binding, run, "01a15dd2", async () => "nope"), /curator reply was not JSON/);
	assert.equal(withGuidance("S"), "S");
	assert.equal(withGuidance("S", "Tie wins to goals."), "S\n\nWin guidance from the user:\nTie wins to goals.");
});

test("curator closes a task: knowledge to topics, a win, then done", async () => {
	const store = openStore(mkdtempSync(path.join(tmpdir(), "ogham-vault-")));
	const curator = openCurator(store, () => compileRules().rules);
	const binding = { ref, title: "Fix sync", role: "worker" as const };
	await store.createTask(ref, { title: "Fix sync" }, now);
	const asked: string[][] = [];
	const reply = (text: string) => async (system: string, input: string) => {
		asked.push([system, input]);
		return text;
	};
	const promotion = {
		topics: [{ slug: "Sync Timer", title: "Sync timer", summary: "How sync runs", entries: ["sync lives in ogham.sh"] }],
		win: { title: "Sync shipped", summary: "The timer holds a lock", impact: "No overlapping syncs", evidence: [] },
	};
	assert.equal(await curator.close(binding, "01a15dd2", reply(JSON.stringify(promotion))), "Closed blizzard/fix-sync. Wrote topics/sync-timer.md, wins.");
	assert.match(asked[0][0], /^A task just closed/);
	assert.match(asked[0][1], /<topics>\nnone\n<\/topics>/);
	const note = readFileSync(store.abs(taskNotePath(ref)), "utf8");
	assert.deepEqual([readFrontmatter(note).status, /^\d{4}-\d\d-\d\dT/.test(readFrontmatter(note).closed)], ["done", true]);
	assert.match(note, /## Log\n\n- \S+ \S+ 01a15dd2 topics: sync-timer\n- \S+ \S+ 01a15dd2 win: Sync shipped\n/);
	assert.match(readFileSync(store.abs("topics/sync-timer.md"), "utf8"), /^- sync lives in ogham\.sh \(\[Fix sync\]\(\.\.\/projects\/blizzard\/fix-sync\/fix-sync\.md\)\)$/m);
	assert.equal((await curator.winRecords())[0].title, "Sync shipped");
	assert.match(readFileSync(store.abs("index.md"), "utf8"), /## Done\n\n- \[Fix sync\]/);

	// The next close sees the topic, and a reply that is no use still closes the task.
	const other = { ref: { project: "blizzard", slug: "tidy-docs" }, title: "Tidy docs", role: "worker" as const };
	await store.createTask(other.ref, { title: "Tidy docs" }, now);
	assert.equal(await curator.close(other, "01a15dd2", reply("nope")), "Closed blizzard/tidy-docs. Promotion failed: promotion reply was not JSON.");
	assert.match(asked[1][1], /<topics>\nsync-timer: Sync timer \(How sync runs\)\n<\/topics>/);
	assert.equal(readFrontmatter(readFileSync(store.abs(taskNotePath(other.ref)), "utf8")).status, "done");
});
