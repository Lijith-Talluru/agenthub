import { spawn } from "node:child_process";
import { BaseCodingProvider } from "./provider-interface.mjs";
import {
  buildAgyPrompt,
  buildSanitizedAgyEnv,
  isAgyAuthErrorMessage,
  parseAgyLoginStatus,
  parseAgyUsageLines,
  resolveAgyBinary,
  resolveAgyModelFlag,
} from "./antigravity-cli-provider.mjs";
import { redactSecrets } from "../security.mjs";

export function classifyPermissionDetails(toolCall = {}) {
  const rawInput = toolCall.rawInput || toolCall.args || {};
  const toolName = String(toolCall.name || toolCall.kind || "tool");
  const actionTitle = String(toolCall.title || toolName);
  const commandLine = rawInput.CommandLine
    ? String(rawInput.CommandLine)
    : rawInput.command
      ? String(rawInput.command)
      : null;

  const affectedFiles = [];
  for (const key of ["TargetFile", "Path", "FilePath", "AbsolutePath", "path", "file_path"]) {
    if (typeof rawInput[key] === "string" && rawInput[key].trim()) {
      affectedFiles.push(rawInput[key].trim());
    }
  }

  let riskLevel = "medium";
  if (commandLine) {
    if (
      /(\brm\s+-rf\b|\bsudo\b|\bmkfs\b|\bdd\s+if=|\bgit\s+push\b|\bgit\s+reset\s+--hard\b|\bdrop\s+table\b|curl.*\|\s*(ba)?sh|\bnpm\s+publish\b)/i.test(
        commandLine,
      )
    ) {
      riskLevel = "high";
    }
  } else if (/read|list|search|grep|find|view/i.test(toolName)) {
    riskLevel = "low";
  }

  return {
    tool_call_id: String(toolCall.toolCallId || toolCall.id || ""),
    tool_name: toolName,
    action_title: actionTitle,
    command_line: commandLine,
    arguments: rawInput,
    affected_files: affectedFiles,
    risk_level: riskLevel,
  };
}

export function extractAcpFileActivity(upd = {}) {
  const rawInput = upd.rawInput || upd.args || {};
  const toolName = String(upd.name || upd.kind || "tool").toLowerCase();
  const candidate =
    rawInput.TargetFile ||
    rawInput.Path ||
    rawInput.FilePath ||
    rawInput.AbsolutePath ||
    rawInput.path ||
    rawInput.file_path ||
    rawInput.SearchDirectory ||
    null;
  if (!candidate || typeof candidate !== "string") return null;

  let action = "accessed";
  if (/write_to_file|create|touch/i.test(toolName)) action = "created";
  else if (/replace|edit|modify|multi_replace|patch/i.test(toolName)) action = "modified";
  else if (/delete|remove|rm/i.test(toolName)) action = "deleted";
  else if (/view|read|grep|find|list|inspect/i.test(toolName)) action = "read";

  return {
    file_path: candidate.trim(),
    action,
    tool_name: String(upd.name || upd.kind || "tool"),
    source: "acp",
    at: new Date().toISOString(),
  };
}

function runStatusCapture(binaryPath, args, { cwd, env, timeoutMs = 15000 }) {
  return new Promise((resolve, reject) => {
    const child = spawn(binaryPath, args, {
      cwd,
      env,
      stdio: ["ignore", "pipe", "pipe"],
      windowsHide: true,
    });
    let stdout = "";
    let stderr = "";
    let settled = false;
    const timer = setTimeout(() => {
      if (settled) return;
      settled = true;
      try { child.kill("SIGTERM"); } catch { /* ignore */ }
      reject(new Error(`Command timed out: ${binaryPath} ${args.join(" ")}`));
    }, timeoutMs);
    child.stdout.setEncoding("utf8");
    child.stderr.setEncoding("utf8");
    child.stdout.on("data", (d) => { stdout += d; });
    child.stderr.on("data", (d) => { stderr += d; });
    child.on("error", (err) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      reject(err);
    });
    child.on("close", (code) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve({ code: code ?? 1, stdout, stderr });
    });
  });
}

/**
 * AntigravityACPProvider drives Google's official `agy acp` JSON-RPC stdio server.
 *
 * Key properties:
 * - Authenticates strictly using the host keyring (`agy login`) for Google AI Pro.
 * - Never auto-approves dangerous actions: intercepts `session/request_permission`
 *   over JSON-RPC and blocks until the iPhone user taps ACCEPT or REJECT.
 * - Supports `session/load` continuation, queued follow-up prompts inside the same
 *   session, `session/cancel` for remote pause/cancel, and real `_meta.antigravity.tier`
 *   + `usage_update` + `agy usage` telemetry.
 */
export class AntigravityACPProvider extends BaseCodingProvider {
  constructor({
    binaryPath,
    checkStatusBeforeRun = true,
    queryUsageAfterRun = true,
    permissionMode = process.env.AGY_ACP_MODE || "default",
    turnTimeoutMs = 1000 * 60 * 18,
    spawnImpl = spawn,
  } = {}) {
    super({ kind: "AntigravitySDKProvider", isManagedRemoteAgentsAPI: false });
    this.binaryPath = resolveAgyBinary(binaryPath);
    this.checkStatusBeforeRun = checkStatusBeforeRun;
    this.queryUsageAfterRun = queryUsageAfterRun;
    this.permissionMode = permissionMode;
    this.turnTimeoutMs = turnTimeoutMs;
    this.spawnImpl = spawnImpl;
  }

  async checkAuthStatus({ cwd, env } = {}) {
    const res = await runStatusCapture(this.binaryPath, ["login", "--status"], {
      cwd: cwd || process.cwd(),
      env: env || buildSanitizedAgyEnv(),
      timeoutMs: 15000,
    });
    const combined = `${res.stdout}\n${res.stderr}`.trim();
    const parsed = parseAgyLoginStatus(combined);
    if (res.code !== 0 || !parsed.signedIn) {
      const err = new Error(
        `Antigravity CLI authentication required on persistent worker (${combined || `exit ${res.code}`}). Run \`agy login --no-browser\` once on the host VM.`,
      );
      err.isAuthError = true;
      throw err;
    }
    return parsed;
  }

  async execute(context) {
    const onLog = typeof context.onLog === "function" ? context.onLog : async () => {};
    const onFileActivity = typeof context.onFileActivity === "function" ? context.onFileActivity : async () => {};
    const onPermissionRequest = typeof context.onPermissionRequest === "function" ? context.onPermissionRequest : null;
    const onSessionReady = typeof context.onSessionReady === "function" ? context.onSessionReady : async () => {};
    const onNextQueuedPrompt = typeof context.onNextQueuedPrompt === "function" ? context.onNextQueuedPrompt : async () => null;
    const onControlRegister = typeof context.onControlRegister === "function" ? context.onControlRegister : () => {};
    const workspaceDir = context.workspaceDir || process.cwd();
    const env = buildSanitizedAgyEnv(process.env, context.extraEnv || {});
    const secrets = context.secrets || [];

    let authIdentity = context.antigravityAuth?.account_identity || null;
    if (this.checkStatusBeforeRun) {
      const status = await this.checkAuthStatus({ cwd: workspaceDir, env });
      if (status.identity) authIdentity = status.identity;
      await onLog(
        "INFO",
        `Authenticated via official Antigravity ACP (${authIdentity || "Google OAuth"}; Google AI Pro quota, interactive permission gating active).`,
        "log",
        { runner: "agy_acp", identity: authIdentity },
      );
    }

    const acpArgs = ["acp"];
    const child = this.spawnImpl(this.binaryPath, acpArgs, {
      cwd: workspaceDir,
      env,
      stdio: ["pipe", "pipe", "pipe"],
      windowsHide: true,
    });

    let nextRpcId = 1;
    const pendingRpc = new Map();
    let stdoutBuf = "";
    let stderrBuf = "";
    let currentSessionId = null;
    let tierInfo = null;
    let availableModels = [];
    let resolvedModel = resolveAgyModelFlag(context.model);
    let latestUsage = null;
    let responseChunks = "";
    const planSteps = [];
    let closed = false;
    let pausedOrCancelled = false;

    const writeRpc = (obj) => {
      if (closed || !child.stdin.writable) return;
      child.stdin.write(JSON.stringify(obj) + "\n");
    };

    const callRpc = (method, params, timeoutMs = 60000) =>
      new Promise((resolve, reject) => {
        if (closed) {
          reject(new Error(`ACP process already exited before calling ${method}`));
          return;
        }
        const id = nextRpcId++;
        const timer = timeoutMs > 0
          ? setTimeout(() => {
              pendingRpc.delete(id);
              reject(new Error(`ACP RPC ${method} timed out after ${Math.round(timeoutMs / 1000)}s`));
            }, timeoutMs)
          : null;
        pendingRpc.set(id, { resolve, reject, timer, method });
        writeRpc({ jsonrpc: "2.0", id, method, params });
      });

    onControlRegister({
      cancelCurrentTurn: () => {
        pausedOrCancelled = true;
        if (currentSessionId) {
          writeRpc({ jsonrpc: "2.0", method: "session/cancel", params: { sessionId: currentSessionId } });
        }
      },
      terminate: () => {
        pausedOrCancelled = true;
        try { child.kill("SIGTERM"); } catch { /* ignore */ }
      },
    });

    const handlePermissionRpc = async (msg) => {
      const params = msg.params || {};
      const details = classifyPermissionDetails(params.toolCall || {});
      const options = Array.isArray(params.options) ? params.options : [];
      const rpcReqId = String(msg.id);

      await onLog(
        "WARN",
        `Antigravity paused for permission (${details.tool_name}): ${details.command_line || details.action_title}`,
        "tool",
        { risk_level: details.risk_level, tool_call_id: details.tool_call_id, affected_files: details.affected_files },
      );

      let decision = "REJECTED";
      let chosenOptionId = null;

      if (onPermissionRequest) {
        const resolved = await onPermissionRequest({
          ...details,
          acp_session_id: currentSessionId,
          rpc_request_id: rpcReqId,
          options,
        });
        decision = resolved?.decision === "ACCEPTED" ? "ACCEPTED" : "REJECTED";
        chosenOptionId = resolved?.decision_option_id || null;
      }

      if (!chosenOptionId) {
        const matchKind = decision === "ACCEPTED" ? "allow" : "reject";
        const found = options.find((o) => String(o.kind || "").toLowerCase().includes(matchKind));
        chosenOptionId = found?.optionId || (decision === "ACCEPTED" ? "allow" : "deny");
      }

      await onLog(
        decision === "ACCEPTED" ? "PASS" : "WARN",
        `Permission ${decision} by user for ${details.tool_name} (${chosenOptionId}).`,
        "tool",
        { decision, option_id: chosenOptionId },
      );

      writeRpc({
        jsonrpc: "2.0",
        id: msg.id,
        result: { outcome: { outcome: "selected", optionId: chosenOptionId } },
      });
    };

    const handleSessionUpdate = async (params) => {
      const upd = params?.update;
      if (!upd || typeof upd !== "object") return;

      if (upd.sessionUpdate === "tool_call" || upd.sessionUpdate === "tool_call_update") {
        const fileActivity = extractAcpFileActivity(upd);
        if (fileActivity) {
          void onFileActivity({
            ...fileActivity,
            file_path: redactSecrets(fileActivity.file_path, secrets),
          }).catch(() => {});
        }
        const status = upd.status;
        if (status === "completed" || status === "failed" || status === "rejected" || upd.sessionUpdate === "tool_call") {
          const toolName = upd.name || "tool";
          const entryKind = toolName === "run_command" ? "terminal" : "tool";
          const rawInput = upd.rawInput || upd.args || {};
          const detail = rawInput.CommandLine ? `\`${rawInput.CommandLine}\`` : rawInput.TargetFile || rawInput.Path || "";
          const line = redactSecrets(`Tool ${toolName} (${status || "started"})${detail ? `: ${detail}` : ""}`, secrets);
          planSteps.push(line);
          await onLog(status === "failed" || status === "rejected" ? "WARN" : "INFO", line, entryKind, {
            tool_name: toolName,
            status: status || "started",
            tool_call_id: upd.toolCallId,
            file_path: fileActivity?.file_path || null,
          });
        }
      } else if (upd.sessionUpdate === "agent_message_chunk") {
        const text = upd.content?.text || "";
        if (text) responseChunks += text;
      } else if (upd.sessionUpdate === "usage_update") {
        const turnUsage = upd._meta?.antigravity?.turnUsage;
        if (turnUsage) {
          latestUsage = turnUsage;
        }
      }
    };

    const incomingQueue = [];
    let draining = false;
    const processMessage = async (msg) => {
      if (msg.id !== undefined && msg.method === "session/request_permission") {
        await handlePermissionRpc(msg);
        return;
      }
      if (msg.id !== undefined && (Object.hasOwn(msg, "result") || Object.hasOwn(msg, "error"))) {
        const waiter = pendingRpc.get(msg.id);
        if (waiter) {
          pendingRpc.delete(msg.id);
          if (waiter.timer) clearTimeout(waiter.timer);
          if (msg.error) {
            const err = new Error(msg.error.message || JSON.stringify(msg.error));
            err.rpcCode = msg.error.code;
            if (isAgyAuthErrorMessage(err.message) || msg.error.code === -32000) {
              err.isAuthError = true;
            }
            waiter.reject(err);
          } else {
            waiter.resolve(msg.result);
          }
        }
        return;
      }
      if (msg.method === "session/update") {
        await handleSessionUpdate(msg.params);
      }
    };

    const enqueueLine = (line) => {
      const trimmed = line.trim();
      if (!trimmed) return;
      let parsed;
      try {
        parsed = JSON.parse(trimmed);
      } catch {
        return;
      }
      incomingQueue.push(parsed);
      if (!draining) {
        draining = true;
        (async () => {
          while (incomingQueue.length > 0) {
            const next = incomingQueue.shift();
            try {
              await processMessage(next);
            } catch (e) {
              await onLog("WARN", `ACP message handler warning: ${e.message}`, "log", {});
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
    child.stderr.on("data", (d) => { stderrBuf += d; });

    const exitPromise = new Promise((resolve) => {
      child.on("close", (code) => {
        closed = true;
        if (stdoutBuf.trim()) enqueueLine(stdoutBuf);
        for (const [, waiter] of pendingRpc) {
          if (waiter.timer) clearTimeout(waiter.timer);
          waiter.reject(new Error(`Antigravity ACP server exited unexpectedly (code ${code}): ${stderrBuf.trim()}`));
        }
        pendingRpc.clear();
        resolve(code ?? 0);
      });
    });

    try {
      await callRpc("initialize", {
        protocolVersion: 1,
        clientCapabilities: { fs: { readTextFile: false, writeTextFile: false }, terminal: false },
      });

      let sessionResult = null;
      let resumedExisting = false;
      if (context.existingSessionId) {
        try {
          sessionResult = await callRpc("session/load", {
            sessionId: context.existingSessionId,
            cwd: workspaceDir,
            mcpServers: [],
          });
          currentSessionId = sessionResult?.sessionId || context.existingSessionId;
          resumedExisting = true;
          await onLog("STEP", `Resumed Antigravity ACP session (${currentSessionId}).`, "plan", {
            session_id: currentSessionId,
          });
        } catch {
          sessionResult = null;
        }
      }

      if (!sessionResult) {
        sessionResult = await callRpc("session/new", {
          cwd: workspaceDir,
          mcpServers: [],
        });
        currentSessionId = sessionResult.sessionId;
      }

      tierInfo = sessionResult._meta?.antigravity?.tier || null;
      availableModels = sessionResult.models?.availableModels || [];
      resolvedModel = resolvedModel || sessionResult.models?.currentModelId || "gemini-4-hydrogen-high";

      if (this.permissionMode) {
        try {
          await callRpc("session/set_mode", { sessionId: currentSessionId, modeId: this.permissionMode });
        } catch {
          // Non-fatal if mode is already default
        }
      }

      await onSessionReady({
        sessionId: currentSessionId,
        cwd: workspaceDir,
        tier: tierInfo,
        availableModels,
        currentModelId: resolvedModel,
      });

      let turnCount = 0;
      const initialPromptText = buildAgyPrompt(context, resumedExisting);
      const firstResult = await callRpc(
        "session/prompt",
        { sessionId: currentSessionId, prompt: [{ type: "text", text: initialPromptText }] },
        this.turnTimeoutMs,
      );
      turnCount += 1;
      if (firstResult?.usage) latestUsage = firstResult.usage;

      // Drain any follow-up instructions queued while Antigravity was executing or paused on permission
      while (!pausedOrCancelled) {
        const queued = await onNextQueuedPrompt({ sessionId: currentSessionId });
        if (!queued || !queued.prompt_text) break;
        await onLog("STEP", `Executing queued follow-up prompt (#${queued.position ?? turnCount + 1}): ${queued.prompt_text}`, "plan", {
          prompt_id: queued.id,
        });
        const nextResult = await callRpc(
          "session/prompt",
          { sessionId: currentSessionId, prompt: [{ type: "text", text: queued.prompt_text }] },
          this.turnTimeoutMs,
        );
        turnCount += 1;
        if (nextResult?.usage) latestUsage = nextResult.usage;
        if (queued.onCompleted) await queued.onCompleted();
      }

      let quotaSnapshots = [];
      if (this.queryUsageAfterRun) {
        try {
          const usageRes = await runStatusCapture(this.binaryPath, ["usage"], {
            cwd: workspaceDir,
            env,
            timeoutMs: 10000,
          });
          if (usageRes.code === 0) quotaSnapshots = parseAgyUsageLines(usageRes.stdout);
        } catch {
          // Optional official CLI telemetry
        }
      }

      const totalTokens = typeof latestUsage?.totalTokens === "number" ? latestUsage.totalTokens : null;
      const summaryText = redactSecrets(responseChunks.trim() || "Completed Antigravity ACP task.", secrets);
      const tierName = tierInfo?.name || "Google AI Pro";
      const quotaNote = quotaSnapshots.length > 0
        ? ` Quota: ${quotaSnapshots.map((q) => `${q.window}: ${q.remaining}`).join(", ")}.`
        : "";

      return {
        summary: summaryText,
        planSummary: planSteps.length > 0 ? planSteps.slice(0, 10).join("\n") : null,
        agentExplanation: summaryText,
        antigravitySessionId: currentSessionId,
        acpCwd: workspaceDir,
        antigravityTier: tierName,
        lastUsageSnapshot: {
          tier: tierInfo,
          model: resolvedModel,
          availableModels,
          turnUsage: latestUsage,
          quotaSnapshots,
          capturedAt: new Date().toISOString(),
        },
        edits: [],
        quotaSnapshots,
        usageRecord: {
          provider_kind: "AntigravitySDKProvider",
          model: resolvedModel,
          tokens_used: totalTokens,
          requests_count: turnCount,
          estimated_cost_usd: 0,
          telemetry_available: totalTokens !== null,
          notes: `Executed via official Antigravity ACP (${authIdentity || "Google OAuth"}, ${tierName}; 0 API/Vertex billing).${quotaNote}`.trim(),
        },
      };
    } finally {
      try {
        if (!closed && child.stdin.writable) child.stdin.end();
      } catch { /* ignore */ }
      try {
        if (!closed) child.kill("SIGTERM");
      } catch { /* ignore */ }
      await Promise.race([exitPromise, new Promise((r) => setTimeout(r, 1000))]);
    }
  }
}
