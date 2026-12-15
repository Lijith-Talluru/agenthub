import { execFile } from "node:child_process";
import { promisify } from "node:util";
import fs from "node:fs/promises";
import path from "node:path";

const execFileAsync = promisify(execFile);

async function runGit(args, { cwd, env } = {}) {
  const { stdout, stderr } = await execFileAsync("git", args, {
    cwd,
    env: { ...process.env, ...env, GIT_TERMINAL_PROMPT: "0" },
    maxBuffer: 20 * 1024 * 1024,
  });
  return { stdout: stdout.trimEnd(), stderr: stderr.trimEnd() };
}

function buildAuthenticatedUrl(cloneUrl, accessToken) {
  if (!accessToken) return cloneUrl;
  const parsed = new URL(cloneUrl);
  parsed.username = "x-access-token";
  parsed.password = accessToken;
  return parsed.toString();
}

export async function prepareIsolatedWorkspace({
  workspaceRoot,
  taskId,
  cloneUrl,
  baseBranch = "main",
  featureBranch,
  isRevision = false,
  preserveExistingWorkspace = false,
  accessToken = null,
}) {
  const workspaceDir = path.join(workspaceRoot, taskId);
  const authUrl = buildAuthenticatedUrl(cloneUrl, accessToken);
  let hasExistingRepo = false;
  if (preserveExistingWorkspace) {
    try {
      await fs.access(path.join(workspaceDir, ".git"));
      hasExistingRepo = true;
    } catch {
      hasExistingRepo = false;
    }
  }

  let checkedOutExisting = false;
  if (hasExistingRepo) {
    await runGit(["config", "user.name", "AgentHub Cloud Worker"], { cwd: workspaceDir });
    await runGit(["config", "user.email", "agenthub-worker@users.noreply.github.com"], { cwd: workspaceDir });
    await runGit(["remote", "set-url", "origin", cloneUrl], { cwd: workspaceDir });
    try {
      await runGit(["fetch", authUrl, `${baseBranch}:refs/remotes/origin/${baseBranch}`], { cwd: workspaceDir });
    } catch { /* offline or private mirror recovery continues with local objects */ }
    const { stdout: currentBranch } = await runGit(["rev-parse", "--abbrev-ref", "HEAD"], { cwd: workspaceDir }).catch(() => ({ stdout: "" }));
    if (currentBranch.trim() === featureBranch) {
      checkedOutExisting = true;
    } else {
      await runGit(["checkout", "-B", featureBranch], { cwd: workspaceDir });
      checkedOutExisting = true;
    }
  } else {
    await fs.rm(workspaceDir, { recursive: true, force: true });
    await fs.mkdir(workspaceDir, { recursive: true });
    await runGit(["clone", "--no-tags", authUrl, workspaceDir]);

    await runGit(["config", "user.name", "AgentHub Cloud Worker"], { cwd: workspaceDir });
    await runGit(["config", "user.email", "agenthub-worker@users.noreply.github.com"], { cwd: workspaceDir });
    await runGit(["remote", "set-url", "origin", cloneUrl], { cwd: workspaceDir });

    if (isRevision) {
      try {
        await runGit(["fetch", authUrl, `${featureBranch}:refs/remotes/origin/${featureBranch}`], {
          cwd: workspaceDir,
        });
        await runGit(["checkout", "-B", featureBranch, `refs/remotes/origin/${featureBranch}`], {
          cwd: workspaceDir,
        });
        checkedOutExisting = true;
      } catch {
        checkedOutExisting = false;
      }
    }

    if (!checkedOutExisting) {
      await runGit(["checkout", baseBranch], { cwd: workspaceDir });
      await runGit(["checkout", "-B", featureBranch], { cwd: workspaceDir });
    }
  }

  const { stdout: baseSha } = await runGit(["rev-parse", "HEAD"], { cwd: workspaceDir });
  let mergeBaseSha = baseSha;
  try {
    const { stdout: mb } = await runGit(["merge-base", "HEAD", `origin/${baseBranch}`], { cwd: workspaceDir });
    if (mb) mergeBaseSha = mb;
  } catch {
    mergeBaseSha = baseSha;
  }
  return { workspaceDir, baseSha, mergeBaseSha, checkedOutExisting };
}

export function parseUnifiedDiff(diffText, summariesByPath = {}) {
  if (!diffText.trim()) return [];
  const fileBlocks = diffText.split(/^diff --git /m).filter(Boolean);
  const parsedFiles = [];

  for (const block of fileBlocks) {
    const lines = block.split(/\r?\n/);
    const header = lines[0] ?? "";
    const match = header.match(/^a\/(.+?)\s+b\/(.+)$/);
    const filePath = match ? match[2] : "unknown";

    let kind = "Modified";
    if (block.includes("\nnew file mode ")) kind = "Added";
    else if (block.includes("\ndeleted file mode ")) kind = "Deleted";

    let additions = 0;
    let deletions = 0;
    let oldLine = 0;
    let newLine = 0;
    const diffLines = [];

    for (const line of lines) {
      if (line.startsWith("@@")) {
        const hunk = line.match(/^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@/);
        if (hunk) {
          oldLine = Number(hunk[1]);
          newLine = Number(hunk[2]);
        }
        diffLines.push({
          old_line_number: null,
          new_line_number: null,
          kind: "hunkHeader",
          content: line,
        });
      } else if (
        line.startsWith("index ") ||
        line.startsWith("--- ") ||
        line.startsWith("+++ ") ||
        line.startsWith("new file mode") ||
        line.startsWith("deleted file mode") ||
        line === header
      ) {
        continue;
      } else if (line.startsWith("+")) {
        additions += 1;
        diffLines.push({
          old_line_number: null,
          new_line_number: newLine,
          kind: "addition",
          content: line,
        });
        newLine += 1;
      } else if (line.startsWith("-")) {
        deletions += 1;
        diffLines.push({
          old_line_number: oldLine,
          new_line_number: null,
          kind: "deletion",
          content: line,
        });
        oldLine += 1;
      } else if (line.startsWith(" ")) {
        diffLines.push({
          old_line_number: oldLine,
          new_line_number: newLine,
          kind: "context",
          content: line.slice(1),
        });
        oldLine += 1;
        newLine += 1;
      }
    }

    parsedFiles.push({
      path: filePath,
      kind,
      additions,
      deletions,
      summary: summariesByPath[filePath] ?? `${kind} ${filePath}`,
      diff_lines: diffLines.slice(0, 250),
    });
  }

  return parsedFiles;
}

export async function collectWorkingTreeChanges(workspaceDir, baseSha, summariesByPath = {}) {
  await runGit(["add", "-A"], { cwd: workspaceDir });
  const { stdout: diffText } = await runGit(["diff", "--cached", baseSha], { cwd: workspaceDir });
  return parseUnifiedDiff(diffText, summariesByPath);
}

export async function collectLocalWorkspaceChanges(workspaceDir, summariesByPath = {}) {
  try {
    await fs.access(path.join(workspaceDir, ".git"));
  } catch {
    return [];
  }
  const { stdout: diffText } = await runGit(["diff", "HEAD"], { cwd: workspaceDir }).catch(() => ({ stdout: "" }));
  const parsed = parseUnifiedDiff(diffText, summariesByPath);
  const seen = new Set(parsed.map((f) => f.path));

  const { stdout: porcelain } = await runGit(["status", "--porcelain"], { cwd: workspaceDir }).catch(() => ({ stdout: "" }));
  for (const line of String(porcelain || "").split(/\r?\n/)) {
    if (!line.trim()) continue;
    const status = line.slice(0, 2).trim();
    const relPath = line.slice(3).trim();
    if (!relPath || seen.has(relPath)) continue;
    seen.add(relPath);
    parsed.push({
      path: relPath,
      kind: status === "??" || status === "A" ? "Added" : status === "D" ? "Deleted" : "Modified",
      additions: 0,
      deletions: 0,
      summary: summariesByPath[relPath] ?? `${status === "??" ? "Untracked" : "Local change"} ${relPath}`,
      diff_lines: [],
    });
  }
  return parsed;
}

export async function commitWorkingTree(workspaceDir, message) {
  await runGit(["add", "-A"], { cwd: workspaceDir });
  const { stdout: statusOut } = await runGit(["status", "--porcelain"], { cwd: workspaceDir });
  if (!statusOut.trim()) {
    const { stdout: headSha } = await runGit(["rev-parse", "--short", "HEAD"], { cwd: workspaceDir });
    return { committed: false, commitSha: headSha };
  }
  await runGit(["commit", "-m", message], { cwd: workspaceDir });
  const { stdout: commitSha } = await runGit(["rev-parse", "--short", "HEAD"], { cwd: workspaceDir });
  return { committed: true, commitSha };
}

export async function pushFeatureBranch({
  workspaceDir,
  cloneUrl,
  featureBranch,
  baseBranch,
  accessToken = null,
}) {
  if (!featureBranch || featureBranch === baseBranch || featureBranch === "main" || featureBranch === "master") {
    throw new Error(`Safety guard: refusing to push protected branch "${featureBranch}".`);
  }
  const authUrl = buildAuthenticatedUrl(cloneUrl, accessToken);
  await runGit(["push", "-u", authUrl, `HEAD:refs/heads/${featureBranch}`], { cwd: workspaceDir });
  const { stdout: commitSha } = await runGit(["rev-parse", "--short", "HEAD"], { cwd: workspaceDir });
  return { pushed: true, commitSha };
}

export async function rollbackFeatureBranch({
  workspaceDir,
  cloneUrl,
  featureBranch,
  baseBranch,
  accessToken = null,
}) {
  if (!featureBranch || featureBranch === baseBranch || featureBranch === "main" || featureBranch === "master") {
    throw new Error(`Safety guard: refusing to rollback protected branch "${featureBranch}".`);
  }
  await runGit(["revert", "--no-edit", "HEAD"], { cwd: workspaceDir });
  const { stdout: rollbackCommitSha } = await runGit(["rev-parse", "--short", "HEAD"], { cwd: workspaceDir });
  if (accessToken) {
    const authUrl = buildAuthenticatedUrl(cloneUrl, accessToken);
    await runGit(["push", "-u", authUrl, `HEAD:refs/heads/${featureBranch}`], { cwd: workspaceDir });
  }
  return { rolledBack: true, rollbackCommitSha };
}
