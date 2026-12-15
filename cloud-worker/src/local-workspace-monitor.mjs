import fs from "node:fs";
import fsp from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { detectFrameworkAndCommands } from "./project-inspector.mjs";
import { parseAgyUsageLines, resolveAgyBinary } from "./providers/antigravity-cli-provider.mjs";

const execFileAsync = promisify(execFile);

const IGNORED_DIRS = new Set([
  ".git",
  ".auth-home",
  ".ag-sessions",
  "node_modules",
  ".next",
  "dist",
  "build",
  ".build",
  "DerivedData",
  "__pycache__",
  ".venv",
]);

function isProjectDir(dirPath) {
  const markers = [
    ".git",
    "package.json",
    "Package.swift",
    "AgentHub.xcodeproj",
    "pyproject.toml",
    "requirements.txt",
    "Cargo.toml",
    "go.mod",
  ];
  return markers.some((m) => fs.existsSync(path.join(dirPath, m))) ||
    fs.readdirSync(dirPath).some((entry) => entry.endsWith(".xcodeproj") || entry.endsWith(".xcworkspace"));
}

async function execGit(args, cwd) {
  try {
    const { stdout } = await execFileAsync("git", args, { cwd, timeout: 4000, windowsHide: true });
    return String(stdout || "").trim();
  } catch {
    return "";
  }
}

async function findMostRecentFile(dirPath, depth = 0, state = { bestPath: null, bestMtimeMs: 0, count: 0 }) {
  if (depth > 3 || state.count > 400) return state;
  let entries = [];
  try {
    entries = await fsp.readdir(dirPath, { withFileTypes: true });
  } catch {
    return state;
  }
  for (const entry of entries) {
    if (IGNORED_DIRS.has(entry.name) || entry.name.startsWith(".")) continue;
    const full = path.join(dirPath, entry.name);
    if (entry.isDirectory()) {
      await findMostRecentFile(full, depth + 1, state);
    } else if (entry.isFile()) {
      state.count += 1;
      try {
        const stat = await fsp.stat(full);
        if (stat.mtimeMs > state.bestMtimeMs) {
          state.bestMtimeMs = stat.mtimeMs;
          state.bestPath = full;
        }
      } catch {
        // ignore transient file
      }
    }
  }
  return state;
}

export function decodeFolderUriToPath(folderUri) {
  if (!folderUri || typeof folderUri !== "string") return null;
  if (!folderUri.startsWith("file://")) return path.resolve(folderUri);
  try {
    const parsed = new URL(folderUri);
    let p = decodeURIComponent(parsed.pathname);
    if (process.platform === "win32" && /^\/[a-zA-Z]:/.test(p)) {
      p = p.slice(1);
    }
    return path.resolve(p);
  } catch {
    return null;
  }
}

export function parseIdeWindowTitle(title) {
  const clean = String(title || "").trim();
  if (!clean) return { projectName: null, activeTab: null };
  // Antigravity IDE uses "<workspace> - Antigravity IDE - <activeFile>" or "<activeFile> - <workspace> - Antigravity IDE"
  const parts = clean.split(" - ").map((p) => p.trim()).filter(Boolean);
  const ideIdx = parts.findIndex((p) => /^antigravity(\s+ide)?$/i.test(p));
  if (ideIdx === 1 && parts.length >= 3) {
    return { projectName: parts[0], activeTab: parts.slice(2).join(" - ") };
  }
  if (ideIdx === 1 && parts.length === 2) {
    return { projectName: parts[0], activeTab: null };
  }
  if (ideIdx === 2 && parts.length >= 3) {
    return { projectName: parts[1], activeTab: parts[0] };
  }
  return { projectName: parts[0] || null, activeTab: null };
}

async function queryRunningAntigravityWindowTitles() {
  if (process.platform !== "win32") return [];
  try {
    const { stdout } = await execFileAsync(
      "powershell.exe",
      [
        "-NoProfile",
        "-NonInteractive",
        "-Command",
        "Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'Antigravity' } | ForEach-Object { $_.MainWindowTitle }",
      ],
      { timeout: 3000, windowsHide: true },
    );
    return String(stdout || "")
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter(Boolean);
  } catch {
    return [];
  }
}

export async function inspectAntigravityIdeState({
  storagePaths = [
    path.join(process.env.APPDATA || "", "Antigravity IDE", "User", "globalStorage", "storage.json"),
    path.join(process.env.APPDATA || "", "Antigravity", "User", "globalStorage", "storage.json"),
  ],
  windowTitlesOverride = null,
} = {}) {
  const windowTitles = Array.isArray(windowTitlesOverride)
    ? windowTitlesOverride
    : await queryRunningAntigravityWindowTitles();
  const ideRunning = windowTitles.length > 0;
  const parsedTitles = windowTitles.map(parseIdeWindowTitle);

  const openFolders = new Map(); // lowerPath -> { path, focused, activeTab }
  let activeWindowPath = null;
  let activeWindowName = null;

  for (const stPath of storagePaths) {
    if (!stPath || !fs.existsSync(stPath)) continue;
    try {
      const raw = JSON.parse(fs.readFileSync(stPath, "utf8"));
      const wsState = raw?.windowsState;
      const lastFolder = decodeFolderUriToPath(wsState?.lastActiveWindow?.folder);
      if (lastFolder && fs.existsSync(lastFolder)) {
        activeWindowPath = lastFolder;
        activeWindowName = path.basename(lastFolder);
      }

      if (ideRunning && Array.isArray(wsState?.openedWindows)) {
        for (const win of wsState.openedWindows) {
          const folderPath = decodeFolderUriToPath(win?.folder);
          if (!folderPath || !fs.existsSync(folderPath)) continue;
          const folderName = path.basename(folderPath).toLowerCase();
          const titleHit = parsedTitles.find((t) => t.projectName && t.projectName.toLowerCase() === folderName);
          const focused = Boolean(
            (lastFolder && lastFolder.toLowerCase() === folderPath.toLowerCase()) || titleHit,
          );
          openFolders.set(folderPath.toLowerCase(), {
            path: folderPath,
            focused,
            activeTab: titleHit?.activeTab || null,
          });
        }
      }
      break;
    } catch {
      // ignore corrupted/transient storage.json
    }
  }

  return {
    ideRunning,
    openFolders,
    activeWindowPath: ideRunning ? activeWindowPath : null,
    activeWindowName: ideRunning ? activeWindowName : null,
    parsedTitles,
  };
}

export async function collectAgyCliVersion(agyBinary = resolveAgyBinary()) {
  try {
    const { stdout } = await execFileAsync(agyBinary, ["--version"], {
      timeout: 5000,
      windowsHide: true,
    });
    const firstLine = String(stdout || "").trim().split(/\r?\n/)[0]?.trim();
    return firstLine || null;
  } catch {
    return null;
  }
}

export function readVerifiedActiveEditorFile(dataDir) {
  // Only return a focused editor path if a real IDE companion extension wrote a fresh signal (<120s).
  // Never guess or fake this from filesystem mtime or ACP tool calls.
  if (!dataDir) return null;
  const signalPath = path.join(dataDir, "active-editor.json");
  try {
    if (!fs.existsSync(signalPath)) return null;
    const stat = fs.statSync(signalPath);
    if (Date.now() - stat.mtimeMs > 120_000) return null;
    const parsed = JSON.parse(fs.readFileSync(signalPath, "utf8"));
    const candidate = typeof parsed?.file_path === "string" ? parsed.file_path.trim() : "";
    return candidate || null;
  } catch {
    return null;
  }
}

export async function collectAgyUsageTelemetry(agyBinary = resolveAgyBinary()) {
  try {
    const { stdout } = await execFileAsync(agyBinary, ["usage"], {
      timeout: 10_000,
      windowsHide: true,
    });
    const windows = parseAgyUsageLines(String(stdout || ""));
    return {
      available: windows.length > 0,
      source: "agy_usage",
      windows,
      captured_at: new Date().toISOString(),
    };
  } catch (err) {
    return {
      available: false,
      source: "agy_usage",
      windows: [],
      error: err instanceof Error ? err.message : String(err),
      captured_at: new Date().toISOString(),
    };
  }
}

export function resolveDiscoveryRoots(env = process.env, { repoRoot = null } = {}) {
  const roots = new Set();
  if (env.AGENTHUB_WORKSPACE_ROOT) {
    roots.add(path.resolve(env.AGENTHUB_WORKSPACE_ROOT));
  }
  if (env.SPARKFLOW_EXTRA_WORKSPACE_ROOTS) {
    for (const part of env.SPARKFLOW_EXTRA_WORKSPACE_ROOTS.split(path.delimiter)) {
      if (part.trim()) roots.add(path.resolve(part.trim()));
    }
  } else if (repoRoot && fs.existsSync(repoRoot)) {
    const parent = path.dirname(path.resolve(repoRoot));
    if (parent && parent !== path.parse(parent).root) {
      roots.add(parent);
    }
  }
  return Array.from(roots).filter((r) => fs.existsSync(r));
}

export async function inspectSingleWorkspace(
  wsPath,
  { recentEvents = [], activeEditorFile = null, isLiveOpen = false, isFocusedWindow = false, liveSource = null } = {},
) {
  const absPath = path.resolve(wsPath);
  const name = path.basename(absPath);
  const hasGit = fs.existsSync(path.join(absPath, ".git"));
  const branch = hasGit ? (await execGit(["rev-parse", "--abbrev-ref", "HEAD"], absPath)) || "main" : "local";
  const remoteUrl = hasGit ? await execGit(["remote", "get-url", "origin"], absPath) : "";
  const porcelain = hasGit ? await execGit(["status", "--porcelain"], absPath) : "";
  const changedFiles = porcelain
    ? porcelain
        .split(/\r?\n/)
        .map((l) => l.trimEnd())
        .filter(Boolean)
        .slice(0, 30)
        .map((l) => ({
          status: l.slice(0, 2).trim() || "M",
          path: l.slice(3).trim(),
        }))
    : [];

  const frameworkInfo = await detectFrameworkAndCommands(absPath).catch(() => ({ framework: "Local Project" }));
  const recent = await findMostRecentFile(absPath);
  const newestRel = recent.bestPath ? path.relative(absPath, recent.bestPath).replace(/\\/g, "/") : null;
  const newestAt = recent.bestMtimeMs > 0 ? new Date(recent.bestMtimeMs).toISOString() : null;

  let matchingEditor = null;
  if (activeEditorFile) {
    if (activeEditorFile.toLowerCase().startsWith(absPath.toLowerCase())) {
      matchingEditor = path.relative(absPath, activeEditorFile).replace(/\\/g, "/");
    } else if (!path.isAbsolute(activeEditorFile) && isLiveOpen) {
      matchingEditor = activeEditorFile;
    }
  }

  return {
    name,
    project_kind: remoteUrl ? "hybrid" : "local",
    workspace_path: absPath,
    current_branch: branch,
    git_remote_url: remoteUrl || null,
    framework: frameworkInfo?.framework || null,
    is_dirty: changedFiles.length > 0,
    changed_files_summary: changedFiles,
    recent_file_events: recentEvents.slice(0, 25),
    recently_modified_file: recentEvents[0]?.file_path || newestRel,
    recently_modified_at: recentEvents[0]?.at || newestAt,
    active_editor_file: matchingEditor,
    is_live_open: Boolean(isLiveOpen),
    is_focused_window: Boolean(isFocusedWindow),
    live_source: liveSource,
    status: isLiveOpen ? "RUNNING" : "READY",
    last_active_at: newestAt || new Date().toISOString(),
  };
}

export async function discoverLocalWorkspaces(
  roots,
  { dataDir = null, recentEventsByWorkspace = new Map(), ideState = null, activeTaskPaths = [] } = {},
) {
  const seenPaths = new Set();
  const discovered = [];
  const signalEditorFile = readVerifiedActiveEditorFile(dataDir);
  const activeTaskSet = new Set(activeTaskPaths.map((p) => path.resolve(p).toLowerCase()));
  const openMap = ideState?.openFolders || new Map();

  const registerPath = async (candidatePath) => {
    const candidate = path.resolve(candidatePath);
    const key = candidate.toLowerCase();
    if (seenPaths.has(key) || !fs.existsSync(candidate)) return;
    seenPaths.add(key);
    const ideEntry = openMap.get(key);
    const acpActive = activeTaskSet.has(key);
    const isLiveOpen = Boolean(ideEntry || acpActive);
    const liveSource = acpActive ? "antigravity_acp" : (ideEntry ? "antigravity_ide" : null);
    const editorFile = ideEntry?.activeTab || signalEditorFile;

    const info = await inspectSingleWorkspace(candidate, {
      recentEvents: recentEventsByWorkspace.get(key) || [],
      activeEditorFile: editorFile,
      isLiveOpen,
      isFocusedWindow: Boolean(ideEntry?.focused || acpActive),
      liveSource,
    });
    discovered.push(info);
  };

  // 1. Register every currently open Antigravity IDE window or active ACP workspace first
  for (const ideWin of openMap.values()) {
    await registerPath(ideWin.path);
  }
  for (const activeP of activeTaskPaths) {
    await registerPath(activeP);
  }

  // 2. Discover saved local projects across configured roots
  for (const root of roots) {
    if (!fs.existsSync(root)) continue;
    let entries = [];
    try {
      entries = await fsp.readdir(root, { withFileTypes: true });
    } catch {
      continue;
    }
    for (const entry of entries) {
      if (!entry.isDirectory()) continue;
      if (IGNORED_DIRS.has(entry.name) || entry.name.startsWith(".")) continue;
      const candidate = path.resolve(root, entry.name);
      const key = candidate.toLowerCase();
      if (seenPaths.has(key)) continue;
      let valid = false;
      try {
        valid = isProjectDir(candidate) || path.resolve(root) === path.resolve(process.env.AGENTHUB_WORKSPACE_ROOT || "");
      } catch {
        valid = false;
      }
      if (!valid) continue;
      await registerPath(candidate);
      if (discovered.length >= 30) break;
    }
    if (discovered.length >= 30) break;
  }

  return discovered;
}

export class WorkspaceActivityWatcher {
  constructor({ onWorkspaceChanged } = {}) {
    this.onWorkspaceChanged = onWorkspaceChanged;
    this.watchers = new Map();
    this.recentEvents = new Map();
    this.debounceTimer = null;
  }

  syncWatchedPaths(workspacePaths) {
    const desired = new Set(workspacePaths.map((p) => path.resolve(p)));
    for (const [watchedPath, watcher] of this.watchers.entries()) {
      if (!desired.has(watchedPath)) {
        try { watcher.close(); } catch { /* ignore */ }
        this.watchers.delete(watchedPath);
      }
    }
    for (const dirPath of desired) {
      if (this.watchers.has(dirPath) || !fs.existsSync(dirPath)) continue;
      try {
        const w = fs.watch(dirPath, { recursive: true }, (eventType, filename) => {
          if (!filename) return;
          const rel = String(filename).replace(/\\/g, "/");
          const topSeg = rel.split("/")[0];
          if (IGNORED_DIRS.has(topSeg) || rel.startsWith(".git/") || rel.includes("/.git/")) return;

          const key = dirPath.toLowerCase();
          const full = path.join(dirPath, rel);
          const action = eventType === "rename" ? (fs.existsSync(full) ? "created_or_renamed" : "deleted") : "modified";
          const entry = {
            file_path: rel,
            action,
            source: "fs_watch",
            at: new Date().toISOString(),
          };
          const prev = this.recentEvents.get(key) || [];
          const deduped = prev.filter((e) => !(e.file_path === rel && Date.now() - Date.parse(e.at) < 1500));
          this.recentEvents.set(key, [entry, ...deduped].slice(0, 25));

          clearTimeout(this.debounceTimer);
          this.debounceTimer = setTimeout(() => {
            this.onWorkspaceChanged?.(dirPath, entry);
          }, 900);
        });
        this.watchers.set(dirPath, w);
      } catch {
        // Recursive fs.watch may fail on restricted paths; periodic scan still catches changes.
      }
    }
  }

  close() {
    clearTimeout(this.debounceTimer);
    for (const watcher of this.watchers.values()) {
      try { watcher.close(); } catch { /* ignore */ }
    }
    this.watchers.clear();
  }
}
