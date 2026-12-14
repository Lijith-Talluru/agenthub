import { execFile, spawn } from "node:child_process";
import { promisify } from "node:util";
import fs from "node:fs/promises";
import path from "node:path";
import os from "node:os";
import { fileURLToPath } from "node:url";
import { BaseCodingProvider } from "./provider-interface.mjs";

const execFileAsync = promisify(execFile);
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_PYTHON_RUNNER = path.join(__dirname, "antigravity_sdk_runner.py");

export function parseAgyEventLine(line) {
  const prefix = "[AGY_EVENT] ";
  if (!line.startsWith(prefix)) return null;
  try {
    const parsed = JSON.parse(line.slice(prefix.length));
    return {
      entryKind: String(parsed.kind || "log"),
      severity: String(parsed.severity || "INFO"),
      message: String(parsed.message || ""),
      metadata: typeof parsed.metadata === "object" && parsed.metadata ? parsed.metadata : {},
    };
  } catch {
    return null;
  }
}

/**
 * Primary coding engine integrating with Google's official Antigravity Python SDK (`google-antigravity`)
 * or a configured Antigravity SDK endpoint/CLI in a headless cloud container.
 * Streams live `[AGY_EVENT]` thought, plan, tool, and terminal telemetry lines as the agent runs.
 */
export class AntigravitySDKProvider extends BaseCodingProvider {
  constructor({
    sdkCommand = process.env.ANTIGRAVITY_SDK_COMMAND,
    sdkEndpoint = process.env.ANTIGRAVITY_SDK_ENDPOINT,
    sdkApiKey = process.env.ANTIGRAVITY_SDK_API_KEY,
    pythonExecutable = process.env.AGENTHUB_PYTHON_BIN || (process.platform === "win32" ? "python" : "python3"),
    pythonRunnerPath = DEFAULT_PYTHON_RUNNER,
    fetchImpl = fetch,
    execImpl = null,
  } = {}) {
    super({ kind: "AntigravitySDKProvider", isManagedRemoteAgentsAPI: false });
    this.sdkCommand = sdkCommand;
    this.sdkEndpoint = sdkEndpoint;
    this.sdkApiKey = sdkApiKey;
    this.pythonExecutable = pythonExecutable;
    this.pythonRunnerPath = pythonRunnerPath;
    this.fetchImpl = fetchImpl;
    this.execImpl = execImpl;
  }

  async _runStreamingProcess(command, args, options, onLog) {
    if (this.execImpl) {
      const { stdout, stderr } = await this.execImpl(command, args, options);
      for (const line of String(stderr || "").split(/\r?\n/).filter(Boolean)) {
        const evt = parseAgyEventLine(line);
        if (evt) {
          await onLog?.(evt.severity, evt.message, evt.entryKind, evt.metadata);
        } else {
          await onLog?.("INFO", line, "log", {});
        }
      }
      return { stdout, stderr };
    }

    return await new Promise((resolve, reject) => {
      const child = spawn(command, args, {
        cwd: options.cwd,
        env: options.env,
        stdio: ["ignore", "pipe", "pipe"],
      });

      let stdout = "";
      let stderrFull = "";
      let stderrBuf = "";
      let logQueue = Promise.resolve();

      const enqueueStderrLine = (line) => {
        const trimmed = line.trim();
        if (!trimmed) return;
        const evt = parseAgyEventLine(trimmed);
        logQueue = logQueue.then(() => {
          if (evt) {
            return onLog?.(evt.severity, evt.message, evt.entryKind, evt.metadata);
          }
          return onLog?.("INFO", trimmed, "log", {});
        }).catch(() => {});
      };

      child.stdout.on("data", (chunk) => {
        stdout += chunk.toString("utf8");
      });

      child.stderr.on("data", (chunk) => {
        const text = chunk.toString("utf8");
        stderrFull += text;
        stderrBuf += text;
        const lines = stderrBuf.split(/\r?\n/);
        stderrBuf = lines.pop() ?? "";
        for (const l of lines) enqueueStderrLine(l);
      });

      child.on("error", (err) => reject(err));
      child.on("close", async (code) => {
        if (stderrBuf) enqueueStderrLine(stderrBuf);
        await logQueue;
        if (code !== 0) {
          const err = new Error(`Antigravity SDK runner exited with code ${code}`);
          err.stderr = stderrFull;
          reject(err);
          return;
        }
        resolve({ stdout, stderr: stderrFull });
      });
    });
  }

  async execute(context) {
    const model = context.model || "antigravity-agent-sdk-v1";
    await context.onLog?.(
      "INFO",
      `Executing primary engine AntigravitySDKProvider (${model}) in isolated workspace`,
      "log",
      {},
    );

    if (this.sdkEndpoint) {
      const response = await this.fetchImpl(this.sdkEndpoint, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          ...(this.sdkApiKey ? { Authorization: `Bearer ${this.sdkApiKey}` } : {}),
        },
        body: JSON.stringify({
          taskId: context.taskId,
          workspaceDir: context.workspaceDir,
          model,
          instructions: context.instructionsText,
          messages: context.messages,
          repoFiles: context.repoFiles.slice(0, 200),
          frameworkInfo: context.frameworkInfo,
        }),
      });

      if (!response.ok) {
        const errText = await response.text();
        throw new Error(`Antigravity SDK endpoint failed (${response.status}): ${errText.slice(0, 400)}`);
      }
      const result = await response.json();
      return {
        summary: String(result.summary ?? "Applied changes via AntigravitySDKProvider."),
        planSummary: result.plan_summary ?? null,
        agentExplanation: result.agent_explanation ?? result.summary ?? null,
        agentQuestion: result.agent_question ?? null,
        antigravitySessionId: result.antigravity_session_id ?? context.taskId ?? null,
        edits: Array.isArray(result.edits) ? result.edits : [],
        usageRecord: {
          provider_kind: "AntigravitySDKProvider",
          model,
          tokens_used: typeof result.usage_telemetry?.tokens_used === "number" ? result.usage_telemetry.tokens_used : null,
          requests_count: 1,
          estimated_cost_usd: null,
          telemetry_available: Boolean(result.usage_telemetry?.telemetry_available ?? false),
          notes: "Executed via Antigravity SDK endpoint.",
        },
      };
    }

    const authContext = context.antigravityAuth ?? null;
    const isolatedHome = context.isolatedHome || path.join(os.tmpdir(), `agenthub-ag-home-${Date.now()}`);
    await fs.mkdir(isolatedHome, { recursive: true });

    const childEnv = {
      ...process.env,
      HOME: isolatedHome,
    };
    if (authContext?.secret) {
      childEnv.AGENTHUB_ANTIGRAVITY_AUTH_MODE = String(authContext.auth_mode || "gemini_api_key");
      if (authContext.auth_mode === "gemini_api_key" || authContext.auth_mode === "vertex_express_key") {
        childEnv.ANTIGRAVITY_API_KEY = String(authContext.secret);
      } else if (authContext.auth_mode === "cloud_adc") {
        const adcPath = path.join(isolatedHome, "adc.json");
        await fs.writeFile(adcPath, String(authContext.secret), { encoding: "utf8", mode: 0o600 });
        childEnv.GOOGLE_APPLICATION_CREDENTIALS = adcPath;
      } else if (authContext.auth_mode === "agy_cli_session") {
        const agyDir = path.join(isolatedHome, ".gemini", "antigravity-cli");
        await fs.mkdir(agyDir, { recursive: true });
        await fs.writeFile(path.join(agyDir, "session.json"), String(authContext.secret), { encoding: "utf8", mode: 0o600 });
        childEnv.AGENTHUB_AGY_SESSION_FILE = path.join(agyDir, "session.json");
      }
    }

    const promptFile = path.join(os.tmpdir(), `agenthub-ag-sdk-${Date.now()}.json`);
    await fs.writeFile(
      promptFile,
      JSON.stringify({
        taskId: context.taskId ?? null,
        sessionDir: context.sessionDir ?? null,
        workspaceDir: context.workspaceDir,
        model,
        instructions: context.instructionsText,
        messages: context.messages,
        frameworkInfo: context.frameworkInfo,
      }),
      "utf8",
    );

    try {
      const command = this.sdkCommand || this.pythonExecutable;
      const args = this.sdkCommand
        ? ["--input", promptFile]
        : [this.pythonRunnerPath, "--input", promptFile];

      const { stdout } = await this._runStreamingProcess(
        command,
        args,
        {
          cwd: context.workspaceDir,
          env: childEnv,
        },
        context.onLog,
      );

      const parsed = JSON.parse(stdout);
      const telemetryAvailable = Boolean(parsed.usage_telemetry?.telemetry_available ?? false);
      const tokensUsed = typeof parsed.usage_telemetry?.tokens_used === "number"
        ? parsed.usage_telemetry.tokens_used
        : null;

      return {
        summary: String(parsed.summary ?? "Applied changes via Google Antigravity Python SDK."),
        planSummary: parsed.plan_summary ?? null,
        agentExplanation: parsed.agent_explanation ?? parsed.summary ?? null,
        agentQuestion: parsed.agent_question ?? null,
        antigravitySessionId: parsed.antigravity_session_id ?? context.taskId ?? null,
        edits: Array.isArray(parsed.edits) ? parsed.edits : [],
        usageRecord: {
          provider_kind: "AntigravitySDKProvider",
          model,
          tokens_used: tokensUsed,
          requests_count: 1,
          estimated_cost_usd: null,
          telemetry_available: telemetryAvailable,
          notes: telemetryAvailable
            ? "Executed via google-antigravity Python SDK with live ChatResponse telemetry."
            : "Executed via google-antigravity Python SDK; quota telemetry unavailable.",
        },
      };
    } catch (error) {
      const rawStderr = error?.stderr ? String(error.stderr).trim() : "";
      let extractedDetail = rawStderr || error.message;
      const lines = rawStderr.split(/\r?\n/).filter((l) => l && !l.startsWith("[AGY_EVENT] "));
      if (lines.length > 0) {
        const tail = lines[lines.length - 1];
        try {
          const parsedErr = JSON.parse(tail);
          if (parsedErr?.error) extractedDetail = String(parsedErr.error);
        } catch {
          extractedDetail = lines.join("\n");
        }
      }
      throw new Error(`AntigravitySDKProvider execution failed: ${extractedDetail.slice(0, 700)}`);
    } finally {
      await fs.rm(promptFile, { force: true });
    }
  }
}

export { execFileAsync };
