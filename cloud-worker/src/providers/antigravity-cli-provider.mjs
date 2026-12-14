import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn } from "node:child_process";
import { BaseCodingProvider } from "./provider-interface.mjs";
import { redactSecrets } from "../security.mjs";

const STRIPPED_ENV_KEYS = [
  "GEMINI_API_KEY",
  "ANTIGRAVITY_API_KEY",
  "GOOGLE_API_KEY",
  "GOOGLE_APPLICATION_CREDENTIALS",
  "GOOGLE_GENAI_USE_VERTEXAI",
  "VERTEX_AI_PROJECT",
  "GITHUB_TOKEN",
  "GITHUB_REPO_TOKEN",
  "GITHUB_WORKER_DISPATCH_TOKEN",
  "AGENTHUB_TOKEN",
  "AGENTHUB_WORKER_CALLBACK_SECRET",
  "SUPABASE_SERVICE_ROLE_KEY",
  "SUPABASE_SECRET_KEY",
  "VERCEL_TOKEN",
  "AGENTHUB_VERCEL_TOKEN",
];

const LEGACY_NON_CLI_MODEL_ALIASES = new Set([
  "",
  "default",
  "agy-pro-default",
  "antigravity-agent-sdk-v1",
  "antigravity-agent-fast",
  "gemini-2.5-pro",
  "gemini-2.5-flash",
]);

export function resolveAgyBinary(customPath) {
  if (customPath) return customPath;
  if (process.env.AGY_CLI_BINARY) return process.env.AGY_CLI_BINARY;

  if (process.platform === "win32") {
    const localAppData = process.env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local");
    const winBin = path.join(localAppData, "agy", "bin", "agy.exe");
    if (fs.existsSync(winBin)) return winBin;
    return "agy.exe";
  }

  const unixLocalBin = path.join(os.homedir(), ".local", "bin", "agy");
  if (fs.existsSync(unixLocalBin)) return unixLocalBin;
  return "agy";
}

export function buildSanitizedAgyEnv(baseEnv = process.env, extraEnv = {}) {
  const env = { ...baseEnv, ...extraEnv };
  for (const key of STRIPPED_ENV_KEYS) {
    delete env[key];
  }
  if (!env.AGY_CLI_DISABLE_AUTO_UPDATE) {
    env.AGY_CLI_DISABLE_AUTO_UPDATE = "true";
  }
  return env;
}

export function resolveAgyModelFlag(requestedModel) {
  const override = String(process.env.AGY_DEFAULT_MODEL || "").trim();
  const normalized = String(requestedModel || "").trim();
  if (!normalized || LEGACY_NON_CLI_MODEL_ALIASES.has(normalized)) {
    return override || null;
  }
  return normalized;
}

export function parseAgyLoginStatus(output) {
  const text = String(output || "").trim();
  const match = text.match(/Signed in as\s+([^\s(]+)/i);
  return {
    signedIn: Boolean(match) || /signed in/i.test(text),
    identity: match ? match[1] : null,
    raw: text,
  };
}

export function parseAgyUsageLines(output) {
  const entries = [];
  for (const rawLine of String(output || "").split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line) continue;
    const parts = line.split(/\t+/).map((p) => p.trim()).filter(Boolean);
    if (parts.length >= 3) {
      entries.push({
        scope: parts[0],
        window: parts[1],
        remaining: parts[2],
        resetAt: parts[3] || null,
      });
    }
  }
  return entries;
}

export function isAgyAuthErrorMessage(msg) {
  return /authentication required|not signed in|secret keyring is locked|failed to retrieve token|login --status|unauthorized|credentials?.*missing|re-?authenticate/i.test(
    String(msg || ""),
  );
}

export function buildAgyPrompt(context, useContinuation = false) {
  const messages = Array.isArray(context.messages) ? context.messages : [];
  if (useContinuation && messages.length > 0) {
    const latestUserMessages = [...messages].reverse().find((m) => m.sender === "user");
    const followUp = latestUserMessages?.body || messages[messages.length - 1]?.body || "";
    const memoryNote = context.instructionsText
      ? `\nProject context updates:\n${context.instructionsText.slice(0, 4000)}`
      : "";
    return `${followUp}${memoryNote}\n\nContinue in this repository workspace, update files directly as needed, run relevant tests/builds to verify your changes, and finish with a concise summary of what changed.`;
  }

  const transcript = messages
    .map((m) => `[${String(m.sender || "user").toUpperCase()} - ${m.author_label || "User"}]: ${m.body}`)
    .join("\n\n");

  const repoFilePreview = (context.repoFiles || []).slice(0, 200).join("\n");
  const parts = [
    "You are executing inside the isolated repository workspace for SparkFlow using the official Google Antigravity CLI.",
    "Inspect the codebase, implement the requested changes directly on disk, install dependencies if needed, run relevant tests/lint/build commands, and conclude with a concise plain-text summary of changed files and verification results.",
    context.frameworkInfo?.framework ? `Detected framework: ${context.frameworkInfo.framework}` : "",
    context.instructionsText ? `\nProject instructions & memory:\n${context.instructionsText}` : "",
    repoFilePreview ? `\nRepository files (excerpt):\n${repoFilePreview}` : "",
    transcript ? `\nUser task & conversation:\n${transcript}` : "",
  ];
  return parts.filter(Boolean).join("\n");
}

function runSubprocessCapture(binaryPath, args, { cwd, env, timeoutMs = 20000 }) {
  return new Promise((resolve, reject) => {
    const child = spawn(binaryPath, args, {
      cwd,
      env,
      stdio: ["ignore", "pipe", "pipe"],
      windowsHide: true,
    });
    let stdout = "";
    let stderr = "";
    let finished = false;

    const timer = timeoutMs > 0
      ? setTimeout(() => {
          if (finished) return;
          finished = true;
          try { child.kill("SIGTERM"); } catch { /* ignore */ }
          reject(new Error(`Command timed out after ${timeoutMs}ms: ${binaryPath} ${args.join(" ")}`));
        }, timeoutMs)
      : null;

    child.stdout.setEncoding("utf8");
    child.stderr.setEncoding("utf8");
    child.stdout.on("data", (d) => { stdout += d; });
    child.stderr.on("data", (d) => { stderr += d; });
    child.on("error", (err) => {
      if (finished) return;
      finished = true;
      if (timer) clearTimeout(timer);
      reject(err);
    });
    child.on("close", (code) => {
      if (finished) return;
      finished = true;
      if (timer) clearTimeout(timer);
      resolve({ code: code ?? 1, stdout, stderr });
    });
  });
}

/**
 * AntigravityCLIProvider executes real coding tasks via Google's official
 * `agy` CLI (`agy -p --output-format stream-json`) authenticated via the host OS
 * keyring (`agy login` / Google AI Pro subscription), with zero Vertex AI billing
 * and zero Gemini Developer API keys in the subprocess environment.
 */
export class AntigravityCLIProvider extends BaseCodingProvider {
  constructor({
    binaryPath,
    skipPermissions = true,
    permissionMode = null,
    printTimeout = process.env.AGY_PRINT_TIMEOUT || "15m",
    effort = process.env.AGY_EFFORT || null,
    checkStatusBeforeRun = true,
    queryUsageAfterRun = true,
    timeoutMs = 1000 * 60 * 18,
    spawnImpl = spawn,
  } = {}) {
    super({ kind: "AntigravitySDKProvider", isManagedRemoteAgentsAPI: false });
    this.binaryPath = resolveAgyBinary(binaryPath);
    this.skipPermissions = skipPermissions;
    this.permissionMode = permissionMode;
    this.printTimeout = printTimeout;
    this.effort = effort;
    this.checkStatusBeforeRun = checkStatusBeforeRun;
    this.queryUsageAfterRun = queryUsageAfterRun;
    this.timeoutMs = timeoutMs;
    this.spawnImpl = spawnImpl;
  }

  async checkAuthStatus({ cwd, env } = {}) {
    const statusRes = await runSubprocessCapture(this.binaryPath, ["login", "--status"], {
      cwd: cwd || process.cwd(),
      env: env || buildSanitizedAgyEnv(),
      timeoutMs: 15000,
    });
    const combined = `${statusRes.stdout}\n${statusRes.stderr}`.trim();
    const parsed = parseAgyLoginStatus(combined);
    if (statusRes.code !== 0 || !parsed.signedIn) {
      const err = new Error(
        `Antigravity CLI authentication required on host (${combined || `exit ${statusRes.code}`}). Sign in once on the host via \`agy login\` (or \`agy login --no-browser\` on headless Linux VMs with an unlocked keyring).`,
      );
      err.isAuthError = true;
      throw err;
    }
    return parsed;
  }

  async execute(context) {
    const onLog = typeof context.onLog === "function" ? context.onLog : async () => {};
    const workspaceDir = context.workspaceDir || process.cwd();
    const env = buildSanitizedAgyEnv(process.env, context.extraEnv || {});

    let authIdentity = context.antigravityAuth?.account_identity || null;
    if (this.checkStatusBeforeRun) {
      const status = await this.checkAuthStatus({ cwd: workspaceDir, env });
      if (status.identity) {
        authIdentity = status.identity;
      }
      await onLog(
        "INFO",
        `Authenticated via official Antigravity CLI (${authIdentity || "Google OAuth"}; Google AI Pro quota, zero API/Vertex billing keys injected).`,
        "log",
        { runner: "agy_cli", identity: authIdentity },
      );
    }

    const useContinuation = Boolean(context.existingSessionId);
    const modelSlug = resolveAgyModelFlag(context.model);
    const args = this.buildCliArgs({
      prompt: buildAgyPrompt(context, useContinuation),
      existingSessionId: context.existingSessionId || null,
      model: modelSlug,
    });

    let outcome;
    try {
      outcome = await this.runStreamJson(args, { workspaceDir, env, onLog, secrets: context.secrets });
    } catch (err) {
      // If a fresh workspace directory does not have the prior conversation ID on disk,
      // fall back cleanly once to a full-context prompt in the same task without switching providers.
      if (useContinuation && /conversation.*not found|unknown conversation|no such conversation/i.test(String(err?.message || ""))) {
        await onLog("WARN", "Previous local CLI conversation was not cached in this workspace directory; replaying full conversation context into a new agy session.", "log", {});
        const retryArgs = this.buildCliArgs({
          prompt: buildAgyPrompt(context, false),
          existingSessionId: null,
          model: modelSlug,
        });
        outcome = await this.runStreamJson(retryArgs, { workspaceDir, env, onLog, secrets: context.secrets });
      } else {
        throw err;
      }
    }

    let quotaSnapshots = [];
    if (this.queryUsageAfterRun) {
      try {
        const usageRes = await runSubprocessCapture(this.binaryPath, ["usage"], {
          cwd: workspaceDir,
          env,
          timeoutMs: 10000,
        });
        if (usageRes.code === 0) {
          quotaSnapshots = parseAgyUsageLines(usageRes.stdout);
        }
      } catch {
        // Non-fatal: subscription quota summary is optional telemetry.
      }
    }

    const usage = outcome.usage || null;
    const totalTokens = typeof usage?.total_tokens === "number" ? usage.total_tokens : null;
    const quotaNote = quotaSnapshots.length > 0
      ? ` Subscription quota: ${quotaSnapshots.map((q) => `${q.window}: ${q.remaining}`).join(", ")}.`
      : "";

    return {
      summary: outcome.responseText || "Completed coding task via Antigravity CLI.",
      planSummary: outcome.planSummary || null,
      agentExplanation: outcome.responseText || null,
      antigravitySessionId: outcome.conversationId || context.existingSessionId || null,
      edits: [], // agy CLI mutates files directly in workspaceDir; run-worker collects git diff.
      quotaSnapshots,
      usageRecord: {
        provider_kind: "AntigravitySDKProvider",
        model: outcome.resolvedModel || modelSlug || "agy-pro-default",
        tokens_used: totalTokens,
        requests_count: Math.max(1, Number(outcome.numTurns || 1)),
        estimated_cost_usd: 0,
        telemetry_available: totalTokens !== null,
        notes: `Executed via official Antigravity CLI (${authIdentity || "Google OAuth"}) on Google AI Pro subscription (0 Vertex/Gemini API billing).${quotaNote}`.trim(),
      },
    };
  }

  buildCliArgs({ prompt, existingSessionId, model }) {
    const args = ["-p", prompt, "--output-format", "stream-json"];
    if (this.skipPermissions) {
      args.push("--dangerously-skip-permissions");
    } else if (this.permissionMode) {
      args.push("--mode", this.permissionMode);
    }
    if (existingSessionId) {
      args.push("--conversation", String(existingSessionId));
    }
    if (model) {
      args.push("--model", model);
    }
    if (this.effort) {
      args.push("--effort", String(this.effort));
    }
    if (this.printTimeout) {
      args.push("--print-timeout", String(this.printTimeout));
    }
    return args;
  }

  runStreamJson(args, { workspaceDir, env, onLog, secrets = [] }) {
    return new Promise((resolve, reject) => {
      const child = this.spawnImpl(this.binaryPath, args, {
        cwd: workspaceDir,
        env,
        stdio: ["ignore", "pipe", "pipe"],
        windowsHide: true,
      });

      let stdoutBuf = "";
      let stderrBuf = "";
      let conversationId = null;
      let resolvedModel = null;
      let finalResult = null;
      let responseAccumulator = "";
      let activeResponseChunk = "";
      const planSteps = [];
      let settled = false;

      const timer = setTimeout(() => {
        if (settled) return;
        settled = true;
        try { child.kill("SIGTERM"); } catch { /* ignore */ }
        reject(new Error(`Antigravity CLI execution timed out after ${Math.round(this.timeoutMs / 1000)}s.`));
      }, this.timeoutMs);

      const handleEvent = async (evt) => {
        if (!evt || typeof evt !== "object") return;

        if (evt.event === "init") {
          conversationId = evt.conversation_id || evt.init?.conversation_id || conversationId;
          resolvedModel = evt.init?.model || resolvedModel;
          await onLog(
            "STEP",
            `Antigravity CLI session initialized (${conversationId || "new"}, mode=${evt.init?.permission_mode || "default"}).`,
            "plan",
            { conversation_id: conversationId, permission_mode: evt.init?.permission_mode },
          );
          return;
        }

        if (evt.event === "step_update" && evt.step_update) {
          const step = evt.step_update;
          conversationId = step.conversation_id || conversationId;

          if (step.step_type === "agent_response") {
            if (step.text_delta) {
              activeResponseChunk += step.text_delta;
              responseAccumulator += step.text_delta;
            }
            if (step.state === "DONE" && activeResponseChunk.trim()) {
              const snippet = redactSecrets(activeResponseChunk.trim(), secrets).slice(0, 600);
              activeResponseChunk = "";
              await onLog("INFO", snippet, "thought", { step_index: step.step_index });
            }
          } else if (step.step_type === "tool" && step.state === "DONE") {
            const toolName = step.tool_name || step.tool_info?.name || "tool";
            const params = step.tool_info?.parameters || {};
            const entryKind = toolName === "run_command" ? "terminal" : "tool";
            const summaryDetail = params.CommandLine
              ? `\`${params.CommandLine}\``
              : params.TargetFile || params.Path || params.FilePath || "";
            const errInfo = step.tool_info?.error?.message ? ` — error: ${step.tool_info.error.message}` : "";
            const msg = redactSecrets(`Tool ${toolName}${summaryDetail ? `: ${summaryDetail}` : ""}${errInfo}`, secrets);
            planSteps.push(msg);
            await onLog(step.tool_info?.error ? "WARN" : "INFO", msg, entryKind, {
              tool_name: toolName,
              step_index: step.step_index,
              duration_seconds: step.duration_seconds,
            });
          } else if (step.step_type === "checkpoint" && step.state === "DONE") {
            await onLog("INFO", `Checkpoint saved (step ${step.step_index}).`, "plan", { step_index: step.step_index });
          }
          return;
        }

        if (evt.event === "result" && evt.result) {
          finalResult = evt.result;
          conversationId = evt.result.conversation_id || conversationId;
        }
      };

      const logQueue = [];
      let draining = false;
      const enqueueLine = (line) => {
        const trimmed = line.trim();
        if (!trimmed) return;
        let parsed;
        try {
          parsed = JSON.parse(trimmed);
        } catch {
          return;
        }
        logQueue.push(parsed);
        if (!draining) {
          draining = true;
          (async () => {
            while (logQueue.length > 0) {
              const nextEvt = logQueue.shift();
              try {
                await handleEvent(nextEvt);
              } catch {
                // Keep reading stream even if a log callback transiently fails.
              }
            }
            draining = false;
          })();
        }
      };

      child.stdout.setEncoding("utf8");
      child.stdout.on("data", (chunk) => {
        stdoutBuf += chunk;
        const lines = stdoutBuf.split(/\r?\n/);
        stdoutBuf = lines.pop() ?? "";
        for (const line of lines) enqueueLine(line);
      });

      child.stderr.setEncoding("utf8");
      child.stderr.on("data", (chunk) => {
        stderrBuf += chunk;
      });

      child.on("error", (err) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        reject(new Error(`Failed to spawn Antigravity CLI (${this.binaryPath}): ${err.message}`));
      });

      child.on("close", async (code) => {
        if (stdoutBuf.trim()) enqueueLine(stdoutBuf);
        // Wait briefly for queued async log callbacks to drain.
        while (draining || logQueue.length > 0) {
          await new Promise((r) => setTimeout(r, 10));
        }
        if (settled) return;
        settled = true;
        clearTimeout(timer);

        const errorMsg = finalResult?.error || (code !== 0 ? stderrBuf.trim() || `agy exited with code ${code}` : "");
        if (code !== 0 || (finalResult && finalResult.status !== "SUCCESS")) {
          const err = new Error(redactSecrets(errorMsg || `Antigravity CLI finished with status ${finalResult?.status ?? code}`, secrets));
          if (isAgyAuthErrorMessage(err.message)) {
            err.isAuthError = true;
          }
          reject(err);
          return;
        }

        const responseText = redactSecrets((finalResult?.response || responseAccumulator || "").trim(), secrets);
        resolve({
          conversationId,
          resolvedModel,
          responseText,
          planSummary: planSteps.length > 0 ? planSteps.slice(0, 8).join("\n") : null,
          numTurns: finalResult?.num_turns ?? 1,
          durationSeconds: finalResult?.duration_seconds ?? null,
          usage: finalResult?.usage ?? null,
        });
      });
    });
  }
}
