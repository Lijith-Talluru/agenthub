import fs from "node:fs/promises";
import path from "node:path";
import { resolveInsideWorkspace } from "./security.mjs";

const IGNORED_DIRS = new Set([".git", "node_modules", ".next", "dist", "build", ".astro", ".turbo"]);
const INSTRUCTION_FILES = [
  "AGENTS.md",
  "CLAUDE.md",
  ".github/copilot-instructions.md",
  "README.md",
];

export async function listRepoFiles(workspaceDir, maxFiles = 500) {
  const results = [];

  async function walk(currentDir) {
    if (results.length >= maxFiles) return;
    const entries = await fs.readdir(currentDir, { withFileTypes: true });
    for (const entry of entries) {
      if (results.length >= maxFiles) break;
      if (IGNORED_DIRS.has(entry.name)) continue;
      const fullPath = path.join(currentDir, entry.name);
      const relPath = path.relative(workspaceDir, fullPath).split(path.sep).join("/");
      if (entry.isDirectory()) {
        await walk(fullPath);
      } else {
        results.push(relPath);
      }
    }
  }

  await walk(workspaceDir);
  return results.sort();
}

export async function loadProjectInstructions(workspaceDir, maxCharsPerFile = 6000) {
  const sections = [];
  for (const relPath of INSTRUCTION_FILES) {
    const fullPath = path.join(workspaceDir, relPath);
    try {
      const content = await fs.readFile(fullPath, "utf8");
      sections.push(`--- ${relPath} ---\n${content.slice(0, maxCharsPerFile)}`);
    } catch {
      // Optional file not present.
    }
  }
  return sections.join("\n\n");
}

async function fileExists(filePath) {
  try {
    await fs.access(filePath);
    return true;
  } catch {
    return false;
  }
}

export async function detectFrameworkAndCommands(workspaceDir) {
  const candidateRoots = ["", "apps/web", "web", "frontend", "client"];
  let webRoot = "";
  let pkgPath = path.join(workspaceDir, "package.json");

  for (const candidate of candidateRoots) {
    const checkPath = candidate
      ? path.join(workspaceDir, candidate, "package.json")
      : path.join(workspaceDir, "package.json");
    if (await fileExists(checkPath)) {
      webRoot = candidate;
      pkgPath = checkPath;
      break;
    }
  }

  if (!(await fileExists(pkgPath))) {
    if (await fileExists(path.join(workspaceDir, "Package.swift")) || await fileExists(path.join(workspaceDir, "AgentHub.xcodeproj"))) {
      return {
        framework: "Swift / iOS",
        webRoot: null,
        packageManager: "swift",
        installCommand: null,
        lintCommand: null,
        testCommand: "swift test",
        buildCommand: "swift build",
        startCommand: "swift test",
      };
    }
    return {
      framework: "Static Web",
      webRoot: null,
      packageManager: null,
      installCommand: null,
      lintCommand: null,
      testCommand: null,
      buildCommand: null,
      startCommand: null,
    };
  }

  const pkg = JSON.parse(await fs.readFile(pkgPath, "utf8"));
  const deps = { ...(pkg.dependencies ?? {}), ...(pkg.devDependencies ?? {}) };
  const scripts = pkg.scripts ?? {};

  let packageManager = "npm";
  let installCommand = "npm ci";
  if (await fileExists(path.join(workspaceDir, "pnpm-lock.yaml"))) {
    packageManager = "pnpm";
    installCommand = "pnpm install --frozen-lockfile";
  } else if (await fileExists(path.join(workspaceDir, "yarn.lock"))) {
    packageManager = "yarn";
    installCommand = "yarn install --frozen-lockfile";
  } else if (!(await fileExists(path.join(workspaceDir, "package-lock.json")))) {
    installCommand = "npm install";
  }

  let framework = "Node API";
  let startCommand = scripts.start ? `${packageManager} start` : "npm start";
  if (deps.next) {
    framework = "Next.js";
    startCommand = `${packageManager} run start`;
  } else if (deps.astro) {
    framework = "Astro";
    startCommand = `${packageManager} run preview`;
  } else if (deps.vite) {
    framework = "Vite";
    startCommand = `${packageManager} run preview -- --host`;
  } else if (deps.react || deps["react-scripts"]) {
    framework = "React";
    startCommand = "npx serve -s build";
  }

  const runPrefix = packageManager === "npm" ? "npm run" : packageManager;
  return {
    framework,
    webRoot: webRoot || null,
    packageManager,
    installCommand,
    lintCommand: scripts.lint ? `${runPrefix} lint` : (scripts.typecheck ? `${runPrefix} typecheck` : null),
    testCommand: scripts.test ? `${packageManager} test -- --run` : null,
    buildCommand: scripts.build ? `${runPrefix} build` : null,
    startCommand,
  };
}

export async function applyEditsSafely(workspaceDir, edits) {
  const applied = [];
  for (const edit of edits) {
    const targetPath = resolveInsideWorkspace(workspaceDir, edit.path);
    if (edit.action === "delete") {
      await fs.rm(targetPath, { force: true });
      applied.push({ path: edit.path, action: "delete", summary: edit.summary ?? "Deleted file" });
    } else if (edit.action === "write") {
      await fs.mkdir(path.dirname(targetPath), { recursive: true });
      await fs.writeFile(targetPath, String(edit.content ?? ""), "utf8");
      applied.push({ path: edit.path, action: "write", summary: edit.summary ?? "Updated file" });
    } else {
      throw new Error(`Unsupported edit action: ${edit.action}`);
    }
  }
  return applied;
}
