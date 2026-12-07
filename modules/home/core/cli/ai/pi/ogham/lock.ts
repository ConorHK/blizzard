// Cross-process lock via atomic mkdir.
import { createHash } from "node:crypto";
import { mkdir, rm, stat } from "node:fs/promises";
import { homedir } from "node:os";
import * as path from "node:path";

const STALE_MS = 60_000;
const WAIT_MS = 15_000;

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

export interface LockTimes {
	/** A lock older than this is taken to be left by a dead process. */
	staleMs?: number;
	waitMs?: number;
}

export async function withLock<T>(key: string, fn: () => Promise<T>, times: LockTimes = {}): Promise<T> {
	const { staleMs = STALE_MS, waitMs = WAIT_MS } = times;
	// Private to the user, and outside the vault so sync never commits it.
	const dir = path.join(homedir(), ".cache", "ogham-locks");
	await mkdir(dir, { recursive: true, mode: 0o700 });
	const lock = path.join(dir, createHash("sha1").update(key).digest("hex"));
	const deadline = Date.now() + waitMs;
	for (;;) {
		try {
			await mkdir(lock);
			break;
		} catch (error) {
			if ((error as NodeJS.ErrnoException).code !== "EEXIST") throw error;
			const age = Date.now() - ((await stat(lock).catch(() => undefined))?.mtimeMs ?? Date.now());
			if (age > staleMs) await rm(lock, { recursive: true, force: true });
			else if (Date.now() > deadline) throw new Error(`lock busy for ${key}`);
			else await sleep(50);
		}
	}
	try {
		return await fn();
	} finally {
		await rm(lock, { recursive: true, force: true });
	}
}
