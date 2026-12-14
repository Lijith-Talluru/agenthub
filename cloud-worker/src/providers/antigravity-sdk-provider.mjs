import { execFile } from "node:child_process";
import { promisify } from "node:util";
import fs from "node:fs/promises";
import path from "node:path";
import os from "node:os";
import { fileURLToPath } from "node:url";
import { BaseCodingProvider } from "./provider-interface.mjs";

const execFileAsync = promisify(execFile);
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_PYTHON_RUNNER = path.join(__dirname, "antigravity_sdk_runner.py");

/**
 * Primary coding engine integrating with Google's official Antigravity Python SDK (`google-antigravity`)
 * or a configured Antigravity SDK endpoint/CLI in a headless cloud container.
 * Explicitly NOT a managed Google Remote Agents API (isManagedRemoteAgentsAPI = false)
 * and NEVER simulates Antigravity using plain Gemini API completions.
 */
export class AntigravitySDKProvider extends BaseCodingProvider {
  constructor({
    sdkCommand = process.env.ANTIGRAVITY_SDK_COMMAND,
    sdkEndpoint = process.env.ANTIGRAVITY_SDK_ENDPOINT,
    sdkApiKey = process.env.ANTIGRAVITY_SDK_API_KEY,
    pythonExecutable = process.env.AGENTHUB_PYTHON_BIN || (process.platform === "win32" ? "python" : "python3"),
    pythonRunnerPath = DEFAULT_PYTHON_RUNNER,
    fetchImpl = fetch,
    execImpl = execFileAsync,
  } = {}) {
    super({ kind: "AntigravitySDKProvider", isManagedRemoteAgentsAPI: false });
    this.sdkCommand = sdkCommand;
    this.sdkEndpoint = sdkEndpoint;
    this.sdkApiKey = sdkApiKey;
    this.pythonExecutable = pythonExecutable;
    this.pythonRunnerPath = pythonRunnerPath;
    this.fetchImpl = fetchImpl;
    this.execImpl = execFileAsync === execImpl ? execFileAsync : execImpl;
  }

  async execute(context) {
    const model = context.model || "antigravity-agent-sdk-v1";
    await context.onLog?.(
      "INFO",
      `Executing primary engine AntigravitySDKProvider (${model}) in isolated workspace`,
    );

    if (this.sdkEndpoint) {
      const response = await this.fetchImpl(this.sdkEndpoint, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          ...(this.sdkApiKey ? { Authorization: `Bearer ${this.sdkApiKey}` } : {}),
        },
        body: JSON.stringify({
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
        edits: Array.isArray(result.edits) ? result.edits : [],
        usageRecord: {
          provider_kind: "AntigravitySDKProvider",
          model,
          tokens_used: null,
          requests_count: 1,
          estimated_cost_usd: null,
          telemetry_available: false,
          notes: "Executed via Antigravity SDK endpoint; quota telemetry unavailable.",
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

      const { stdout, stderr } = await this.execImpl(command, args, {
        cwd: context.workspaceDir,
        env: childEnv,
        maxBuffer: 20 * 1024 * 1024,
      });

      if (stderr && context.onLog) {
        for (const line of String(stderr).split(/\r?\n/).filter(Boolean).slice(-12)) {
          await context.onLog("INFO", line);
        }
      }

      const parsed = JSON.parse(stdout);
      return {
        summary: String(parsed.summary ?? "Applied changes via Google Antigravity Python SDK."),
        edits: Array.isArray(parsed.edits) ? parsed.edits : [],
        usageRecord: {
          provider_kind: "AntigravitySDKProvider",
          model,
          tokens_used: null,
          requests_count: 1,
          estimated_cost_usd: null,
          telemetry_available: false,
          notes: "Executed via google-antigravity Python SDK; token quota telemetry unavailable.",
        },
      };
    } catch (error) {
      const detail = error?.stderr ? String(error.stderr).trim() : error.message;
      throw new Error(`AntigravitySDKProvider execution failed: ${detail.slice(0, 500)}`);
    } finally {
      await fs.rm(promptFile, { force: true });
    }
  }
}
