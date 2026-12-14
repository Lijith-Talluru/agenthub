import { execFile } from "node:child_process";
import { promisify } from "node:util";
import fs from "node:fs/promises";
import path from "node:path";
import os from "node:os";
import { BaseCodingProvider } from "./provider-interface.mjs";

const execFileAsync = promisify(execFile);

/**
 * Integrates with the Antigravity SDK runtime inside the isolated cloud worker container.
 * Explicitly NOT a managed Google Remote Agents API (isManagedRemoteAgentsAPI = false).
 */
export class AntigravitySDKProvider extends BaseCodingProvider {
  constructor({
    sdkCommand = process.env.ANTIGRAVITY_SDK_COMMAND,
    sdkEndpoint = process.env.ANTIGRAVITY_SDK_ENDPOINT,
    sdkApiKey = process.env.ANTIGRAVITY_SDK_API_KEY,
    fetchImpl = fetch,
    execImpl = execFileAsync,
  } = {}) {
    super({ kind: "AntigravitySDKProvider", isManagedRemoteAgentsAPI: false });
    this.sdkCommand = sdkCommand;
    this.sdkEndpoint = sdkEndpoint;
    this.sdkApiKey = sdkApiKey;
    this.fetchImpl = fetchImpl;
    this.execImpl = execImpl;
  }

  async execute(context) {
    await context.onLog?.(
      "INFO",
      `Executing AntigravitySDKProvider (${context.model || "antigravity-agent-sdk-v1"}) in isolated workspace`,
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
          model: context.model,
          instructions: context.instructionsText,
          messages: context.messages,
          repoFiles: context.repoFiles.slice(0, 200),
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
      };
    }

    if (this.sdkCommand) {
      const promptFile = path.join(os.tmpdir(), `agenthub-ag-sdk-${Date.now()}.json`);
      await fs.writeFile(
        promptFile,
        JSON.stringify({
          workspaceDir: context.workspaceDir,
          model: context.model,
          instructions: context.instructionsText,
          messages: context.messages,
        }),
        "utf8",
      );

      try {
        const { stdout } = await this.execImpl(this.sdkCommand, ["--input", promptFile], {
          cwd: context.workspaceDir,
          maxBuffer: 10 * 1024 * 1024,
        });
        const parsed = JSON.parse(stdout);
        return {
          summary: String(parsed.summary ?? "Applied changes via AntigravitySDKProvider CLI."),
          edits: Array.isArray(parsed.edits) ? parsed.edits : [],
        };
      } finally {
        await fs.rm(promptFile, { force: true });
      }
    }

    throw new Error(
      "AntigravitySDKProvider requires ANTIGRAVITY_SDK_COMMAND or ANTIGRAVITY_SDK_ENDPOINT in the cloud worker environment.",
    );
  }
}
