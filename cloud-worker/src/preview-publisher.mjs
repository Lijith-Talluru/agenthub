import { isValidCloudPreviewUrl } from "./security.mjs";
import { deployVercelPreview } from "./vercel-preview.mjs";

/**
 * Publishes an isolated HTTPS preview deployment for React, Vite, Next.js, Astro, and static apps.
 * Supports Vercel API (`VERCEL_TOKEN`) or custom preview webhook (`AGENTHUB_PREVIEW_DEPLOY_WEBHOOK`).
 * Never returns a localhost URL.
 */
export async function publishPreviewBuild({
  workspaceDir,
  task,
  frameworkInfo,
  buildPassed,
  failureOutput = null,
  vercelToken = process.env.VERCEL_TOKEN,
  deployWebhookUrl = process.env.AGENTHUB_PREVIEW_DEPLOY_WEBHOOK,
  deployWebhookToken = process.env.AGENTHUB_PREVIEW_DEPLOY_TOKEN,
  fetchImpl = fetch,
}) {
  if (!buildPassed) {
    return {
      status: "FAILED",
      url: null,
      deployment_id: null,
      provider: vercelToken ? "vercel" : "webhook",
      framework: frameworkInfo.framework,
      build_command: frameworkInfo.buildCommand ?? "npm run build",
      start_command: frameworkInfo.startCommand ?? "npm run start",
      build_log_excerpt: failureOutput ? failureOutput.split(/\r?\n/).slice(-10) : ["Build failed"],
      build_error_message: failureOutput ? failureOutput.slice(0, 500) : "Preview build failed",
    };
  }

  if (frameworkInfo.framework === "Swift / iOS" || (frameworkInfo.framework === "Static Web" && !frameworkInfo.buildCommand)) {
    return {
      status: "PENDING",
      url: null,
      deployment_id: null,
      provider: "mock",
      framework: frameworkInfo.framework,
      build_command: frameworkInfo.buildCommand ?? "swift build",
      start_command: frameworkInfo.startCommand ?? "swift test",
      build_log_excerpt: [
        `${frameworkInfo.framework} project without deployable web app root — skipped Vercel web deployment.`,
      ],
      build_error_message: null,
    };
  }

  if (vercelToken && workspaceDir) {
    return deployVercelPreview({
      workspaceDir,
      task,
      frameworkInfo,
      vercelToken,
      fetchImpl,
    });
  }

  if (deployWebhookUrl) {
    const resp = await fetchImpl(deployWebhookUrl, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        ...(deployWebhookToken ? { Authorization: `Bearer ${deployWebhookToken}` } : {}),
      },
      body: JSON.stringify({
        task_id: task.id,
        repository_name: task.repository_name,
        feature_branch: task.feature_branch,
        revision_number: task.revision_count,
        framework: frameworkInfo.framework,
      }),
    });

    if (!resp.ok) {
      return {
        status: "FAILED",
        url: null,
        deployment_id: null,
        provider: "webhook",
        framework: frameworkInfo.framework,
        build_command: frameworkInfo.buildCommand ?? "npm run build",
        start_command: frameworkInfo.startCommand ?? "npm run start",
        build_log_excerpt: [`Preview webhook returned ${resp.status}`],
        build_error_message: await resp.text(),
      };
    }

    const body = await resp.json();
    if (!isValidCloudPreviewUrl(body.url)) {
      throw new Error(`Preview deployment returned disallowed URL: ${body.url}`);
    }
    return {
      status: "READY",
      url: body.url,
      deployment_id: body.deployment_id ?? null,
      provider: "webhook",
      framework: frameworkInfo.framework,
      build_command: frameworkInfo.buildCommand ?? "npm run build",
      start_command: frameworkInfo.startCommand ?? "npm run start",
      build_log_excerpt: body.logs ?? [`Published ${frameworkInfo.framework} preview to ${body.url}`],
      build_error_message: null,
    };
  }

  return {
    status: "PENDING",
    url: null,
    deployment_id: null,
    provider: "mock",
    framework: frameworkInfo.framework,
    build_command: frameworkInfo.buildCommand ?? "npm run build",
    start_command: frameworkInfo.startCommand ?? "npm run start",
    build_log_excerpt: [
      `Detected ${frameworkInfo.framework}`,
      "Build verified in cloud worker. Configure VERCEL_TOKEN or AGENTHUB_PREVIEW_DEPLOY_WEBHOOK to publish live HTTPS URLs.",
    ],
    build_error_message: null,
  };
}
