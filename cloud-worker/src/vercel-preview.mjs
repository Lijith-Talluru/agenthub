import fs from "node:fs/promises";
import path from "node:path";
import { isValidCloudPreviewUrl, redactSecrets } from "./security.mjs";

const IGNORED_PREVIEW_DIRS = new Set([".git", "node_modules", ".next", ".turbo", ".vercel"]);

export function shouldExcludeFromPreviewUpload(relPath) {
  const parts = relPath.split("/");
  if (parts.some((p) => IGNORED_PREVIEW_DIRS.has(p))) return true;
  const base = parts.at(-1) ?? "";
  if (base === ".env" || base.startsWith(".env.")) return true;
  if (base.endsWith(".pem") || base.endsWith(".key") || base.endsWith(".p12")) return true;
  return false;
}

export function mapFrameworkToVercelSlug(frameworkName) {
  switch (frameworkName) {
    case "Next.js":
      return "nextjs";
    case "Vite":
      return "vite";
    case "React":
      return "create-react-app";
    case "Astro":
      return "astro";
    default:
      return null;
  }
}

export async function collectPreviewSourceFiles(workspaceDir, maxFiles = 1000) {
  const files = [];

  async function walk(dir) {
    if (files.length >= maxFiles) return;
    const entries = await fs.readdir(dir, { withFileTypes: true });
    for (const entry of entries) {
      if (files.length >= maxFiles) break;
      const fullPath = path.join(dir, entry.name);
      const relPath = path.relative(workspaceDir, fullPath).split(path.sep).join("/");
      if (shouldExcludeFromPreviewUpload(relPath)) continue;
      if (entry.isDirectory()) {
        await walk(fullPath);
      } else {
        const content = await fs.readFile(fullPath);
        files.push({
          file: relPath,
          data: content.toString("base64"),
          encoding: "base64",
        });
      }
    }
  }

  await walk(workspaceDir);
  return files;
}

export async function deployVercelPreview({
  workspaceDir,
  task,
  frameworkInfo,
  vercelToken = process.env.VERCEL_TOKEN,
  vercelTeamId = process.env.VERCEL_ORG_ID,
  fetchImpl = fetch,
  pollIntervalMs = 3000,
  timeoutMs = 300_000,
}) {
  if (!vercelToken) {
    throw new Error("VERCEL_TOKEN is required for Vercel preview deployments.");
  }

  const files = await collectPreviewSourceFiles(workspaceDir);
  const safeName = `agenthub-prev-${String(task.repository_name || "app")
    .toLowerCase()
    .replace(/[^a-z0-9-]+/g, "-")
    .replace(/^-|-$/g, "")
    .slice(0, 36)}`;

  const query = vercelTeamId ? `?teamId=${encodeURIComponent(vercelTeamId)}` : "";
  const createResp = await fetchImpl(`https://api.vercel.com/v13/deployments${query}`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${vercelToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      name: safeName,
      files,
      // Explicitly never set target: "production" — isolated preview deployment only.
      projectSettings: {
        framework: mapFrameworkToVercelSlug(frameworkInfo.framework),
        buildCommand: frameworkInfo.buildCommand ?? null,
        ...(frameworkInfo.webRoot ? { rootDirectory: frameworkInfo.webRoot } : {}),
      },
      meta: {
        agenthubTaskId: String(task.id),
        agenthubBranch: String(task.feature_branch),
        agenthubRevision: String(task.revision_count ?? 1),
      },
    }),
  });

  if (!createResp.ok) {
    const errText = redactSecrets(await createResp.text(), [vercelToken]);
    return {
      status: "FAILED",
      url: null,
      deployment_id: null,
      provider: "vercel",
      framework: frameworkInfo.framework,
      build_command: frameworkInfo.buildCommand ?? "npm run build",
      start_command: frameworkInfo.startCommand ?? "npm run start",
      build_log_excerpt: [`Vercel deployment request failed (${createResp.status})`],
      build_error_message: errText.slice(0, 500),
    };
  }

  const created = await createResp.json();
  const deploymentId = created.id;
  const deadline = Date.now() + timeoutMs;

  while (Date.now() < deadline) {
    const pollResp = await fetchImpl(`https://api.vercel.com/v13/deployments/${deploymentId}${query}`, {
      headers: { Authorization: `Bearer ${vercelToken}` },
    });

    if (!pollResp.ok) {
      const errText = redactSecrets(await pollResp.text(), [vercelToken]);
      return {
        status: "FAILED",
        url: null,
        deployment_id: deploymentId,
        provider: "vercel",
        framework: frameworkInfo.framework,
        build_command: frameworkInfo.buildCommand ?? "npm run build",
        start_command: frameworkInfo.startCommand ?? "npm run start",
        build_log_excerpt: [`Polling deployment ${deploymentId} failed`],
        build_error_message: errText.slice(0, 500),
      };
    }

    const statusObj = await pollResp.json();
    const state = String(statusObj.readyState ?? statusObj.status ?? "").toUpperCase();

    if (state === "READY") {
      const candidateUrl = statusObj.url?.startsWith("https://")
        ? statusObj.url
        : `https://${statusObj.url}`;
      if (!isValidCloudPreviewUrl(candidateUrl)) {
        throw new Error(`Vercel returned disallowed preview URL: ${candidateUrl}`);
      }
      return {
        status: "READY",
        url: candidateUrl,
        deployment_id: deploymentId,
        provider: "vercel",
        framework: frameworkInfo.framework,
        build_command: frameworkInfo.buildCommand ?? "npm run build",
        start_command: frameworkInfo.startCommand ?? "npm run start",
        build_log_excerpt: [
          `Detected ${frameworkInfo.framework}`,
          `Vercel preview deployment ${deploymentId} READY`,
          `Live URL: ${candidateUrl}`,
        ],
        build_error_message: null,
      };
    }

    if (state === "ERROR" || state === "CANCELED") {
      return {
        status: "FAILED",
        url: null,
        deployment_id: deploymentId,
        provider: "vercel",
        framework: frameworkInfo.framework,
        build_command: frameworkInfo.buildCommand ?? "npm run build",
        start_command: frameworkInfo.startCommand ?? "npm run start",
        build_log_excerpt: [`Vercel deployment ${deploymentId} ended in state ${state}`],
        build_error_message: redactSecrets(statusObj.errorMessage ?? `Preview build ${state}`, [vercelToken]),
      };
    }

    await new Promise((resolve) => setTimeout(resolve, pollIntervalMs));
  }

  return {
    status: "FAILED",
    url: null,
    deployment_id: deploymentId,
    provider: "vercel",
    framework: frameworkInfo.framework,
    build_command: frameworkInfo.buildCommand ?? "npm run build",
    start_command: frameworkInfo.startCommand ?? "npm run start",
    build_log_excerpt: [`Vercel deployment ${deploymentId} timed out after ${timeoutMs}ms`],
    build_error_message: "Preview deployment timed out.",
  };
}

export async function deleteVercelPreviewDeployment({
  deploymentId,
  vercelToken = process.env.VERCEL_TOKEN,
  vercelTeamId = process.env.VERCEL_ORG_ID,
  fetchImpl = fetch,
}) {
  if (!vercelToken || !deploymentId) return false;
  const query = vercelTeamId ? `?teamId=${encodeURIComponent(vercelTeamId)}` : "";
  const resp = await fetchImpl(`https://api.vercel.com/v13/deployments/${deploymentId}${query}`, {
    method: "DELETE",
    headers: { Authorization: `Bearer ${vercelToken}` },
  });
  return resp.ok || resp.status === 404;
}
