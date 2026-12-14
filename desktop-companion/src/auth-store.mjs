import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";

export function defaultStateDir() {
  return process.env.AGENTHUB_COMPANION_HOME || path.join(os.homedir(), ".agenthub-companion");
}

export async function ensureStateDir(stateDir = defaultStateDir()) {
  await fs.mkdir(stateDir, { recursive: true, mode: 0o700 });
  return stateDir;
}

export async function readJsonFile(filePath, fallback) {
  try {
    const raw = await fs.readFile(filePath, "utf8");
    return JSON.parse(raw);
  } catch {
    return fallback;
  }
}

export async function writeJsonFile(filePath, value) {
  await fs.mkdir(path.dirname(filePath), { recursive: true });
  await fs.writeFile(filePath, JSON.stringify(value, null, 2), { encoding: "utf8", mode: 0o600 });
}

export async function loadSession(stateDir = defaultStateDir()) {
  return readJsonFile(path.join(stateDir, "session.json"), null);
}

export async function saveSession(session, stateDir = defaultStateDir()) {
  await ensureStateDir(stateDir);
  await writeJsonFile(path.join(stateDir, "session.json"), session);
}

export async function clearSession(stateDir = defaultStateDir()) {
  await fs.rm(path.join(stateDir, "session.json"), { force: true });
}

export async function loadWatches(stateDir = defaultStateDir()) {
  const data = await readJsonFile(path.join(stateDir, "watches.json"), { watches: [], pendingQueue: [] });
  return {
    watches: Array.isArray(data.watches) ? data.watches : [],
    pendingQueue: Array.isArray(data.pendingQueue) ? data.pendingQueue : [],
  };
}

export async function saveWatches(store, stateDir = defaultStateDir()) {
  await ensureStateDir(stateDir);
  await writeJsonFile(path.join(stateDir, "watches.json"), store);
}
