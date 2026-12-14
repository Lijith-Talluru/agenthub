import { execFile } from "node:child_process";
import { promisify } from "node:util";
import fs from "node:fs/promises";
import path from "node:path";

const execFileAsync = promisify(execFile);

export async function runGit(args, { cwd, env } = {}) {
  const { stdout, stderr } = await execFileAsync("git", args, {
    cwd,
    env: { ...process.env, ...env, GIT_TERMINAL_PROMPT: "0" },
    maxBuffer: 20 * 1024 * 1024,
  });
  return { stdout: stdout.trimEnd(), stderr: stderr.trimEnd() };
}

/**
 * Clones a repository ONLY after explicit user confirmation of destinationFolder.
 */
export async function confirmAndCloneRepository({
  cloneUrl,
  destinationFolder,
  branch = "main",
  accessToken = null,
}) {
  if (!destinationFolder || !path.isAbsolute(destinationFolder)) {
    throw new Error("An absolute destination folder must be confirmed by the user before cloning.");
  }

  const parentDir = path.dirname(destinationFolder);
  await fs.mkdir(parentDir, { recursive: true });

  // Refuse to clone into a non-empty existing directory to avoid overwriting local user files.
  try {
    const entries = await fs.readdir(destinationFolder);
    if (entries.length > 0) {
      throw new Error(`Destination folder '${destinationFolder}' already exists and is not empty.`);
    }
  } catch (err) {
    if (err.code !== "ENOENT") throw err;
  }

  let authUrl = cloneUrl;
  if (accessToken) {
    const parsed = new URL(cloneUrl);
    parsed.username = "x-access-token";
    parsed.password = accessToken;
    authUrl = parsed.toString();
  }

  await runGit(["clone", "--branch", branch, authUrl, destinationFolder]);
  await runGit(["remote", "set-url", "origin", cloneUrl], { cwd: destinationFolder });
  const head = await runGit(["rev-parse", "HEAD"], { cwd: destinationFolder });

  return {
    localPath: destinationFolder,
    branch,
    headSha: head.stdout.trim(),
  };
}

/**
 * Safely inspects working tree & remote divergence without modifying user files.
 */
export async function inspectRepositorySyncState({ localPath, branch = null, fetchRemote = true }) {
  const currentBranch = branch || (await runGit(["rev-parse", "--abbrev-ref", "HEAD"], { cwd: localPath })).stdout.trim();
  const statusRes = await runGit(["status", "--porcelain"], { cwd: localPath });
  const dirtyFiles = statusRes.stdout
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter(Boolean);
  const isDirty = dirtyFiles.length > 0;

  if (fetchRemote) {
    try {
      await runGit(["fetch", "origin"], { cwd: localPath });
    } catch {
      return {
        branch: currentBranch,
        syncStatus: "OFFLINE",
        isDirty,
        dirtyFiles,
        conflictFiles: [],
        localSha: (await runGit(["rev-parse", "HEAD"], { cwd: localPath })).stdout.trim(),
        remoteSha: null,
        aheadCount: 0,
        behindCount: 0,
      };
    }
  }

  const localSha = (await runGit(["rev-parse", "HEAD"], { cwd: localPath })).stdout.trim();
  let remoteSha = null;
  try {
    remoteSha = (await runGit(["rev-parse", `origin/${currentBranch}`], { cwd: localPath })).stdout.trim();
  } catch {
    return {
      branch: currentBranch,
      syncStatus: isDirty ? "DIRTY_UNCOMMITTED" : "LOCAL_AHEAD",
      isDirty,
      dirtyFiles,
      conflictFiles: [],
      localSha,
      remoteSha: null,
      aheadCount: 1,
      behindCount: 0,
    };
  }

  const counts = (await runGit(["rev-list", "--left-right", "--count", `HEAD...origin/${currentBranch}`], { cwd: localPath }))
    .stdout.trim()
    .split(/\s+/);
  const aheadCount = Number(counts[0] || 0);
  const behindCount = Number(counts[1] || 0);

  if (isDirty) {
    return {
      branch: currentBranch,
      syncStatus: "DIRTY_UNCOMMITTED",
      isDirty: true,
      dirtyFiles,
      conflictFiles: [],
      localSha,
      remoteSha,
      aheadCount,
      behindCount,
    };
  }

  if (aheadCount > 0 && behindCount > 0) {
    const conflictFiles = await detectConflictingFiles({ localPath, remoteRef: `origin/${currentBranch}` });
    return {
      branch: currentBranch,
      syncStatus: "CONFLICT",
      isDirty: false,
      dirtyFiles: [],
      conflictFiles,
      localSha,
      remoteSha,
      aheadCount,
      behindCount,
    };
  }

  if (behindCount > 0) {
    return {
      branch: currentBranch,
      syncStatus: "CLOUD_AHEAD",
      isDirty: false,
      dirtyFiles: [],
      conflictFiles: [],
      localSha,
      remoteSha,
      aheadCount,
      behindCount,
    };
  }

  if (aheadCount > 0) {
    return {
      branch: currentBranch,
      syncStatus: "LOCAL_AHEAD",
      isDirty: false,
      dirtyFiles: [],
      conflictFiles: [],
      localSha,
      remoteSha,
      aheadCount,
      behindCount,
    };
  }

  return {
    branch: currentBranch,
    syncStatus: "SYNCED",
    isDirty: false,
    dirtyFiles: [],
    conflictFiles: [],
    localSha,
    remoteSha,
    aheadCount: 0,
    behindCount: 0,
  };
}

async function detectConflictingFiles({ localPath, remoteRef }) {
  try {
    await runGit(["merge-tree", "--write-tree", "HEAD", remoteRef], { cwd: localPath });
    return [];
  } catch (err) {
    const combined = `${err.stdout || ""}\n${err.stderr || ""}`;
    const conflicted = [];
    for (const line of combined.split(/\r?\n/)) {
      const m = line.match(/CONFLICT\s*\([^)]*\):.*?\sin\s+(.+)$/);
      if (m && m[1]) {
        conflicted.push(m[1].trim());
      }
    }
    if (conflicted.length > 0) return Array.from(new Set(conflicted));

    // Fallback: compute overlapping modified paths since merge-base
    try {
      const mb = (await runGit(["merge-base", "HEAD", remoteRef], { cwd: localPath })).stdout.trim();
      const localChanged = new Set(
        (await runGit(["diff", "--name-only", mb, "HEAD"], { cwd: localPath })).stdout.split(/\r?\n/).filter(Boolean),
      );
      const remoteChanged = (await runGit(["diff", "--name-only", mb, remoteRef], { cwd: localPath }))
        .stdout.split(/\r?\n/)
        .filter(Boolean);
      return remoteChanged.filter((f) => localChanged.has(f));
    } catch {
      return [];
    }
  }
}

/**
 * Performs non-destructive bidirectional sync:
 * - Never overwrites DIRTY_UNCOMMITTED local work.
 * - Never forces over CONFLICTs.
 * - Fast-forwards cleanly when CLOUD_AHEAD.
 * - Optionally pushes when LOCAL_AHEAD and allowPushLocal=true.
 */
export async function safeBidirectionalSync({ localPath, branch = null, allowPushLocal = false }) {
  const inspection = await inspectRepositorySyncState({ localPath, branch, fetchRemote: true });

  if (inspection.syncStatus === "DIRTY_UNCOMMITTED" || inspection.syncStatus === "CONFLICT" || inspection.syncStatus === "OFFLINE") {
    return { ...inspection, actionTaken: "none" };
  }

  if (inspection.syncStatus === "CLOUD_AHEAD") {
    await runGit(["merge", "--ff-only", `origin/${inspection.branch}`], { cwd: localPath });
    const refreshed = await inspectRepositorySyncState({ localPath, branch: inspection.branch, fetchRemote: false });
    return { ...refreshed, actionTaken: "pulled_cloud_ff" };
  }

  if (inspection.syncStatus === "LOCAL_AHEAD" && allowPushLocal) {
    await runGit(["push", "origin", inspection.branch], { cwd: localPath });
    const refreshed = await inspectRepositorySyncState({ localPath, branch: inspection.branch, fetchRemote: false });
    return { ...refreshed, actionTaken: "pushed_local" };
  }

  return { ...inspection, actionTaken: "none" };
}

/**
 * Safe recovery when diverged: preserves local HEAD on a backup branch before fast-forwarding a new branch or resolving cleanly.
 */
export async function backupLocalBranchAndTrackCloud({ localPath, branch }) {
  const stamp = new Date().toISOString().replace(/[:.]/g, "-").slice(0, 19);
  const backupBranch = `backup/local-${branch}-${stamp}`;
  await runGit(["branch", backupBranch, "HEAD"], { cwd: localPath });
  const cloudInspectBranch = `agenthub/cloud-incoming-${stamp}`;
  await runGit(["checkout", "-B", cloudInspectBranch, `origin/${branch}`], { cwd: localPath });
  return { backupBranch, cloudInspectBranch };
}
