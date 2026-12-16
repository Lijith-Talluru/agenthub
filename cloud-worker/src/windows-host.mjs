import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { execFileSync, spawn } from "node:child_process";
import { createWorkerServer } from "./worker-server.mjs";
import { executeWorkerTask } from "./run-worker.mjs";
import { parseAgyLoginStatus, resolveAgyBinary } from "./providers/antigravity-cli-provider.mjs";
import {
  collectAgyCliVersion,
  collectAgyUsageTelemetry,
  discoverLiveAntigravitySessions,
  discoverLocalWorkspaces,
  inspectAntigravityIdeState,
  resolveDiscoveryRoots,
  WorkspaceActivityWatcher,
} from "./local-workspace-monitor.mjs";

const TRYCLOUDFLARE_URL_RE = /https:\/\/[a-z0-9-]+\.trycloudflare\.com/i;

export function getDefaultSparkFlowDataDir(env = process.env) {
  if (process.platform === "win32") {
    const base = env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local");
    return path.join(base, "SparkFlow");
  }
  return path.join(os.homedir(), ".sparkflow");
}

export function getDefaultWorkerEnvPath(env = process.env) {
  return path.join(getDefaultSparkFlowDataDir(env), "worker.env");
}

export function parseEnvContent(content) {
  const parsed = {};
  for (const rawLine of String(content || "").split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith("#")) continue;
    const eqIndex = line.indexOf("=");
    if (eqIndex <= 0) continue;
    const key = line.slice(0, eqIndex).trim();
    let value = line.slice(eqIndex + 1).trim();
    if (
      (value.startsWith('"') && value.endsWith('"') && value.length >= 2) ||
      (value.startsWith("'") && value.endsWith("'") && value.length >= 2)
    ) {
      value = value.slice(1, -1);
    }
    if (key) parsed[key] = value;
  }
  return parsed;
}

export function loadEnvFile(filePath = process.env.SPARKFLOW_ENV_FILE || getDefaultWorkerEnvPath(), env = process.env) {
  if (!filePath || !fs.existsSync(filePath)) {
    return { loaded: false, path: filePath, keys: [] };
  }
  const content = fs.readFileSync(filePath, "utf8");
  const parsed = parseEnvContent(content);
  const loadedKeys = [];
  for (const [key, value] of Object.entries(parsed)) {
    if (env[key] === undefined || env[key] === "") {
      env[key] = value;
      loadedKeys.push(key);
    }
  }
  return { loaded: true, path: filePath, keys: loadedKeys };
}

export function extractTryCloudflareUrl(text) {
  const match = String(text || "").match(TRYCLOUDFLARE_URL_RE);
  return match ? match[0] : null;
}

export function resolveCloudflaredBinary(env = process.env) {
  const candidates = [
    env.CLOUDFLARED_PATH,
    path.join(getDefaultSparkFlowDataDir(env), "bin", process.platform === "win32" ? "cloudflared.exe" : "cloudflared"),
    "C:\\Program Files (x86)\\cloudflared\\cloudflared.exe",
    "C:\\Program Files\\cloudflared\\cloudflared.exe",
    "cloudflared",
  ].filter(Boolean);

  for (const candidate of candidates) {
    if (candidate === "cloudflared") return candidate;
    if (fs.existsSync(candidate)) return candidate;
  }
  return "cloudflared";
}

export function validateWindowsHostConfig(env = process.env) {
  const errors = [];
  if (!env.SUPABASE_URL) {
    errors.push("SUPABASE_URL is required in worker.env.");
  }
  if (!env.SUPABASE_SERVICE_ROLE_KEY && !env.SUPABASE_SECRET_KEY) {
    errors.push("SUPABASE_SERVICE_ROLE_KEY (or SUPABASE_SECRET_KEY) is required in worker.env.");
  }
  const callbackSecret = env.AGENTHUB_WORKER_CALLBACK_SECRET || env.AGENTHUB_TOKEN || "";
  if (callbackSecret.length < 16) {
    errors.push("AGENTHUB_WORKER_CALLBACK_SECRET must be set (>= 16 characters) so worker endpoints fail closed.");
  }
  const host = env.HOST || "127.0.0.1";
  if (host !== "127.0.0.1" && host !== "localhost" && host !== "::1") {
    errors.push(`HOST must stay loopback-bound (127.0.0.1/localhost/::1); refusing '${host}'.`);
  }
  return errors;
}

export function applyWindowsHostDefaults(env = process.env) {
  const dataDir = getDefaultSparkFlowDataDir(env);
  if (!env.AGENTHUB_WORKSPACE_ROOT) {
    env.AGENTHUB_WORKSPACE_ROOT = path.join(dataDir, "workspaces");
  }
  if (!env.AGENTHUB_PERSIST_WORKSPACES) {
    env.AGENTHUB_PERSIST_WORKSPACES = "true";
  }
  if (!env.ANTIGRAVITY_RUNNER) {
    env.ANTIGRAVITY_RUNNER = "acp";
  }
  if (!env.AGENTHUB_WORKER_KIND) {
    env.AGENTHUB_WORKER_KIND = "persistent_vm";
  }
  if (!env.AGENTHUB_WORKER_NAME) {
    env.AGENTHUB_WORKER_NAME = `win-${os.hostname().toLowerCase()}`;
  }
  if (!env.HOST) {
    env.HOST = "127.0.0.1";
  }
  if (!env.PORT) {
    env.PORT = "8080";
  }
  if (!env.AGENTHUB_IDLE_SHUTDOWN_MINUTES) {
    env.AGENTHUB_IDLE_SHUTDOWN_MINUTES = "0";
  }
  fs.mkdirSync(env.AGENTHUB_WORKSPACE_ROOT, { recursive: true });
  fs.mkdirSync(path.join(dataDir, "logs"), { recursive: true });
  return env;
}

export function verifyAgyAuthStatus(agyBinary = resolveAgyBinary(process.env.AGY_CLI_BINARY || process.env.AGY_BIN)) {
  for (let attempt = 1; attempt <= 2; attempt += 1) {
    try {
      const out = execFileSync(agyBinary, ["login", "--status"], {
        encoding: "utf8",
        stdio: ["ignore", "pipe", "pipe"],
        timeout: 45000,
      });
      const parsed = parseAgyLoginStatus(out);
      return { authenticated: parsed.signedIn !== false, details: out.trim(), identity: parsed.identity || null };
    } catch (error) {
      const isTimeout = error?.code === "ETIMEDOUT" || /ETIMEDOUT/i.test(String(error?.message || ""));
      if (isTimeout && attempt < 2) {
        continue;
      }
      const stdout = String(error?.stdout || "").trim();
      const stderr = String(error?.stderr || "").trim();
      return {
        authenticated: false,
        identity: null,
        details: stderr || stdout || (error instanceof Error ? error.message : String(error)),
      };
    }
  }
}

export function buildCloudflaredArgs({ port = 8080, host = "127.0.0.1", tunnelToken = "" } = {}) {
  if (tunnelToken) {
    return ["tunnel", "--no-autoupdate", "run"];
  }
  return ["tunnel", "--no-autoupdate", "--url", `http://${host}:${port}`];
}

export async function waitForLocalHealth(url, { timeoutMs = 15000 } = {}) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const resp = await fetch(url);
      if (resp.ok) return true;
    } catch {
      // Retry until ready
    }
    await new Promise((r) => setTimeout(r, 300));
  }
  throw new Error(`Timed out waiting for local worker health endpoint at ${url}`);
}

export async function startWindowsHost({ skipTunnel = false, skipAuthCheck = false } = {}) {
  const envInfo = loadEnvFile();
  applyWindowsHostDefaults(process.env);

  const errors = validateWindowsHostConfig(process.env);
  if (errors.length > 0) {
    throw new Error(
      `Invalid SparkFlow Windows host configuration (${envInfo.path}):\n- ${errors.join("\n- ")}`,
    );
  }

  let antigravityIdentity = process.env.SPARKFLOW_ANTIGRAVITY_IDENTITY || null;
  if (!skipAuthCheck) {
    const auth = verifyAgyAuthStatus();
    if (!auth.authenticated) {
      throw new Error(
        `Antigravity CLI is not authenticated (${auth.details}). Run 'agy login' in your Windows session. Never falling back to Gemini.`,
      );
    }
    if (auth.identity) antigravityIdentity = auth.identity;
    console.log(`[sparkflow-win-host] ${auth.details}`);
  }

  const host = process.env.HOST || "127.0.0.1";
  const port = Number(process.env.PORT || 8080);
  const dataDir = getDefaultSparkFlowDataDir(process.env);
  const workerRepoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
  const discoveryRoots = resolveDiscoveryRoots(process.env, { repoRoot: workerRepoRoot });

  const hostStartedAtMs = Date.now();
  const hostStartedAtIso = new Date(hostStartedAtMs).toISOString();
  const agyCliVersion = skipAuthCheck ? null : await collectAgyCliVersion().catch(() => null);
  let cachedUsage = { available: false, windows: [], captured_at: null };
  let lastUsageFetchMs = 0;
  const tunnelToken = process.env.CLOUDFLARE_TUNNEL_TOKEN || process.env.TUNNEL_TOKEN || "";
  const cloudflaredBin = resolveCloudflaredBinary(process.env);
  let tunnelConnected = Boolean(process.env.AGENTHUB_WORKER_PUBLIC_URL);
  let currentPublicTunnelUrl = process.env.AGENTHUB_WORKER_PUBLIC_URL || null;

  const worker = createWorkerServer({
    workerName: process.env.AGENTHUB_WORKER_NAME,
    workerKind: process.env.AGENTHUB_WORKER_KIND || "persistent_vm",
    callbackSecret: process.env.AGENTHUB_WORKER_CALLBACK_SECRET || process.env.AGENTHUB_TOKEN || "",
    endpointUrl: process.env.AGENTHUB_WORKER_PUBLIC_URL || null,
    idleShutdownMinutes: Number(process.env.AGENTHUB_IDLE_SHUTDOWN_MINUTES || 0),
    executeFn: executeWorkerTask,
  });

  const watcher = new WorkspaceActivityWatcher({
    onWorkspaceChanged: () => {
      const status = worker.activeTasks.size > 0 ? "busy" : "online";
      worker.sendHeartbeat(status).catch(() => {});
    },
  });

  worker.setHeartbeatExtraProvider(async () => {
    if (!skipAuthCheck && Date.now() - lastUsageFetchMs > 180_000) {
      lastUsageFetchMs = Date.now();
      cachedUsage = await collectAgyUsageTelemetry().catch(() => cachedUsage);
    }
    const workerDisplayName = process.env.AGENTHUB_WORKER_NAME || `win-${os.hostname()}`;
    const ideState = skipAuthCheck ? null : await inspectAntigravityIdeState({ workerName: workerDisplayName }).catch(() => null);
    const liveConversationSessions = skipAuthCheck ? new Map() : discoverLiveAntigravitySessions();
    const activeTaskPaths = [];
    const activeSessionsByWorkspace = new Map();
    for (const entry of worker.activeSessionRegistry?.values?.() || []) {
      if (!entry?.workspacePath) continue;
      activeTaskPaths.push(entry.workspacePath);
      if (entry.acpSessionId) {
        const key = path.resolve(entry.workspacePath).toLowerCase();
        const prev = activeSessionsByWorkspace.get(key) || [];
        if (!prev.includes(entry.acpSessionId)) {
          prev.push(entry.acpSessionId);
          activeSessionsByWorkspace.set(key, prev);
        }
      }
    }
    const workspaces = await discoverLocalWorkspaces(discoveryRoots, {
      dataDir,
      recentEventsByWorkspace: watcher.recentEvents,
      ideState,
      activeTaskPaths,
      activeSessionsByWorkspace,
      liveConversationSessions,
      workerName: workerDisplayName,
    }).catch(() => []);
    watcher.syncWatchedPaths(workspaces.map((w) => w.workspace_path));
    return {
      antigravity_identity: antigravityIdentity,
      reconcile_live_windows: true,
      workspaces,
      capabilities: {
        workspace_root: process.env.AGENTHUB_WORKSPACE_ROOT,
        discovered_workspaces_count: workspaces.length,
        live_workspaces_count: workspaces.filter((w) => w.is_live_open).length,
        started_at: hostStartedAtIso,
        uptime_seconds: Math.max(0, Math.floor((Date.now() - hostStartedAtMs) / 1000)),
        tunnel_connected: tunnelConnected && Boolean(currentPublicTunnelUrl),
        tunnel_provider: tunnelToken ? "Cloudflare Named Tunnel" : "Cloudflare Quick Tunnel",
        agy_cli_version: agyCliVersion,
        ide_running: Boolean(ideState?.ideRunning),
        active_window_name: ideState?.activeWindowName || null,
        active_window_path: ideState?.activeWindowPath || null,
        agy_usage: cachedUsage,
      },
    };
  });

  await new Promise((resolve) => {
    worker.server.listen(port, host, resolve);
  });
  await waitForLocalHealth(`http://${host}:${port}/health`);
  console.log(`[sparkflow-win-host] Worker bound strictly to http://${host}:${port} (workspace=${process.env.AGENTHUB_WORKSPACE_ROOT})`);

  let tunnelChild = null;
  let stopping = false;
  let tunnelRestartTimer = null;
  let tunnelAttempt = 0;
  let sawRateLimit = false;

  function launchTunnel() {
    if (stopping || skipTunnel) return;
    sawRateLimit = false;
    const args = buildCloudflaredArgs({ port, host, tunnelToken });
    const childEnv = { ...process.env };
    if (tunnelToken) {
      childEnv.TUNNEL_TOKEN = tunnelToken;
    }

    console.log(`[sparkflow-win-host] Starting Cloudflare Tunnel (${tunnelToken ? "named" : "free-quick-tunnel"}) via ${cloudflaredBin}`);
    const child = spawn(cloudflaredBin, args, {
      env: childEnv,
      stdio: ["ignore", "pipe", "pipe"],
      windowsHide: true,
    });
    tunnelChild = child;

    let currentUrl = process.env.AGENTHUB_WORKER_PUBLIC_URL || null;
    let pendingQuickUrl = null;
    let edgeReady = false;
    if (tunnelToken && currentUrl) {
      worker.setEndpointUrl(currentUrl);
      worker.sendHeartbeat(worker.activeTasks.size > 0 ? "busy" : "online").catch(() => {});
    }

    const publishQuickUrlIfReady = () => {
      if (!tunnelToken && edgeReady && pendingQuickUrl && pendingQuickUrl !== currentUrl) {
        const nextUrl = pendingQuickUrl;
        currentUrl = nextUrl;
        // Brief pause allows trycloudflare.com authoritative DNS propagation before Supabase dispatches.
        setTimeout(() => {
          if (stopping || currentUrl !== nextUrl) return;
          worker.setEndpointUrl(nextUrl);
          worker.sendHeartbeat(worker.activeTasks.size > 0 ? "busy" : "online").catch((err) => {
            console.error("[sparkflow-win-host] Failed updating Supabase endpoint_url:", err);
          });
          console.log(`[sparkflow-win-host] Registered HTTPS tunnel endpoint -> ${nextUrl}`);
        }, 3000);
      }
    };

    const handleOutput = (chunk) => {
      const text = chunk.toString("utf8");
      for (const line of text.split(/\r?\n/)) {
        if (line.trim()) {
          console.log(`[cloudflared] ${line.trim()}`);
        }
      }
      if (text.includes("status 429") || text.includes("Tunnelstore request failed")) {
        sawRateLimit = true;
      }
      if (text.includes("Registered tunnel connection")) {
        tunnelAttempt = 0;
        edgeReady = true;
        tunnelConnected = true;
        publishQuickUrlIfReady();
      }
      if (!tunnelToken) {
        const discovered = extractTryCloudflareUrl(text);
        if (discovered) {
          pendingQuickUrl = discovered;
          currentPublicTunnelUrl = discovered;
          publishQuickUrlIfReady();
        }
      }
    };

    child.stdout?.on("data", handleOutput);
    child.stderr?.on("data", handleOutput);
    child.on("exit", (code, signal) => {
      if (tunnelChild === child) {
        tunnelChild = null;
      }
      if (stopping) return;
      tunnelConnected = false;
      tunnelAttempt += 1;
      const baseDelayMs = Math.min(60000, 3000 * Math.pow(2, Math.min(tunnelAttempt - 1, 4)));
      const delayMs = sawRateLimit ? Math.max(60000, baseDelayMs) : baseDelayMs;
      console.error(`[sparkflow-win-host] cloudflared exited (code=${code}, signal=${signal}); restarting in ${Math.round(delayMs / 1000)}s...`);
      tunnelRestartTimer = setTimeout(launchTunnel, delayMs);
    });
    child.on("error", (err) => {
      console.error("[sparkflow-win-host] cloudflared spawn error:", err);
    });
  }

  launchTunnel();

  const heartbeatInterval = setInterval(() => {
    const status = worker.activeTasks.size > 0 ? "busy" : "online";
    worker.sendHeartbeat(status).catch(() => {});
  }, Number(process.env.AGENTHUB_HEARTBEAT_MS || 12000));

  const queuePollInterval = setInterval(() => {
    worker.pollQueuedTasks().catch(() => {});
  }, Number(process.env.AGENTHUB_QUEUE_POLL_MS || 5000));

  worker.recoverInterruptedTasks()
    .then(() => worker.pollQueuedTasks())
    .catch((err) => {
      console.error("[sparkflow-win-host] Interrupted/queued task recovery failed:", err);
    });

  async function shutdown(signal = "SIGTERM") {
    if (stopping) return;
    stopping = true;
    clearInterval(heartbeatInterval);
    clearInterval(queuePollInterval);
    watcher.close();
    if (tunnelRestartTimer) clearTimeout(tunnelRestartTimer);
    if (tunnelChild && !tunnelChild.killed) {
      tunnelChild.kill("SIGTERM");
    }
    await worker.gracefulShutdown(signal);
  }

  process.on("SIGTERM", () => {
    shutdown("SIGTERM").finally(() => process.exit(0));
  });
  process.on("SIGINT", () => {
    shutdown("SIGINT").finally(() => process.exit(0));
  });

  return { worker, shutdown };
}

const isCliEntry = process.argv[1] && import.meta.url === new URL(`file:///${path.resolve(process.argv[1]).replace(/\\/g, "/")}`).href;
if (isCliEntry) {
  startWindowsHost().catch((err) => {
    console.error("[sparkflow-win-host] Fatal startup error:", err instanceof Error ? err.message : err);
    process.exit(1);
  });
}
