import http from "node:http";
import os from "node:os";
import path from "node:path";
import crypto from "node:crypto";
import { pathToFileURL } from "node:url";
import { executeWorkerTask } from "./run-worker.mjs";
import { SupabaseWorkerClient } from "./supabase-client.mjs";

function verifyIncomingSignature(secret, rawBody, headerValue) {
  if (!secret || !headerValue || !headerValue.startsWith("sha256=")) return false;
  const expected = `sha256=${crypto.createHmac("sha256", secret).update(rawBody, "utf8").digest("hex")}`;
  const a = Buffer.from(expected);
  const b = Buffer.from(headerValue.trim().toLowerCase());
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

export function createWorkerServer({
  workerName = process.env.AGENTHUB_WORKER_NAME || `host-${os.hostname()}`,
  workerKind = process.env.AGENTHUB_WORKER_KIND || "persistent_vm",
  callbackSecret = process.env.AGENTHUB_WORKER_CALLBACK_SECRET || process.env.AGENTHUB_TOKEN || "",
  endpointUrl = process.env.AGENTHUB_WORKER_PUBLIC_URL || null,
  idleShutdownMinutes = Number(process.env.AGENTHUB_IDLE_SHUTDOWN_MINUTES || 0),
  executeFn = executeWorkerTask,
  supabaseClient = new SupabaseWorkerClient(),
} = {}) {
  let currentEndpointUrl = endpointUrl;
  const activeTasks = new Map();
  const activeSessionRegistry = new Map();
  const taskControlRegistry = new Map();
  const permissionDecisions = new Map();
  const permissionWaiters = new Map();
  const permissionBindings = new Map();

  const permissionBroker = {
    bindRequest(permissionRequestId, metadata) {
      if (!permissionRequestId || !metadata) return;
      permissionBindings.set(permissionRequestId, metadata);
    },
    deliver(permissionRequestId, decisionPayload) {
      if (!permissionRequestId) return false;
      const binding = permissionBindings.get(permissionRequestId);
      if (binding) {
        if (decisionPayload?.task_id && String(decisionPayload.task_id) !== String(binding.task_id)) {
          console.warn(`[worker-server] Rejected mismatched task_id permission routing for ${permissionRequestId}`);
          return false;
        }
        if (
          decisionPayload?.acp_session_id &&
          binding.acp_session_id &&
          String(decisionPayload.acp_session_id) !== String(binding.acp_session_id)
        ) {
          console.warn(`[worker-server] Rejected mismatched acp_session_id permission routing for ${permissionRequestId}`);
          return false;
        }
        permissionBindings.delete(permissionRequestId);
      }
      permissionDecisions.set(permissionRequestId, decisionPayload);
      const waiters = permissionWaiters.get(permissionRequestId);
      if (waiters) {
        for (const wake of waiters) wake(decisionPayload);
        permissionWaiters.delete(permissionRequestId);
      }
      return true;
    },
    consumeDecision(permissionRequestId) {
      const hit = permissionDecisions.get(permissionRequestId) ?? null;
      if (hit) permissionDecisions.delete(permissionRequestId);
      return hit;
    },
    waitNext(permissionRequestId, timeoutMs = 1500) {
      const immediate = permissionDecisions.get(permissionRequestId);
      if (immediate) return Promise.resolve(immediate);
      return new Promise((resolve) => {
        let settled = false;
        const wake = (val) => {
          if (settled) return;
          settled = true;
          clearTimeout(timer);
          resolve(val ?? null);
        };
        const timer = setTimeout(() => {
          const set = permissionWaiters.get(permissionRequestId);
          set?.delete(wake);
          wake(null);
        }, timeoutMs);
        if (!permissionWaiters.has(permissionRequestId)) {
          permissionWaiters.set(permissionRequestId, new Set());
        }
        permissionWaiters.get(permissionRequestId).add(wake);
      });
    },
  };

  let shuttingDown = false;
  let lastActivityMs = Date.now();
  let idleTimer = null;

  const launchTask = (taskId, action, prTitle = null, prBody = null) => {
    if (activeTasks.has(taskId)) return false;
    const runPromise = (async () => {
      try {
        await executeFn({
          taskId,
          action,
          prTitle,
          prBody,
          workspaceRoot: process.env.AGENTHUB_WORKSPACE_ROOT || path.join(os.tmpdir(), "agenthub-workspaces"),
          supabaseClient,
          permissionBroker,
          taskControlRegistry,
          activeSessionRegistry,
        });
      } catch (err) {
        console.error(`[worker-server] task ${taskId} failed:`, err.message);
      } finally {
        activeTasks.delete(taskId);
        activeSessionRegistry.delete(taskId);
        taskControlRegistry.delete(taskId);
        lastActivityMs = Date.now();
        void sendHeartbeat();
      }
    })();
    activeTasks.set(taskId, runPromise);
    return true;
  };

  const recoverInterruptedTasks = async () => {
    if (shuttingDown || typeof supabaseClient.fetchInterruptedTasks !== "function") return [];
    const interrupted = await supabaseClient.fetchInterruptedTasks().catch(() => []);
    const recovered = [];
    for (const row of interrupted) {
      if (row?.id && !activeTasks.has(row.id)) {
        launchTask(row.id, "recover");
        recovered.push(row.id);
      }
    }
    if (recovered.length > 0) {
      console.log(`[worker-server] recovered ${recovered.length} interrupted task(s): ${recovered.join(", ")}`);
    }
    return recovered;
  };

  const pollQueuedTasks = async () => {
    if (shuttingDown || typeof supabaseClient.fetchQueuedTasks !== "function") return [];
    const queued = await supabaseClient.fetchQueuedTasks().catch(() => []);
    const started = [];
    for (const row of queued) {
      if (!row?.id || activeTasks.has(row.id)) continue;
      const action = row.status === "REVISION_REQUESTED" ? "revise" : "start";
      if (launchTask(row.id, action)) {
        started.push(row.id);
      }
    }
    if (started.length > 0) {
      console.log(`[worker-server] picked up ${started.length} queued task(s): ${started.join(", ")}`);
    }
    return started;
  };

  const readVerifiedJson = async (req, res) => {
    const chunks = [];
    for await (const chunk of req) chunks.push(chunk);
    const rawBody = Buffer.concat(chunks).toString("utf8");
    const signature = req.headers["x-agenthub-signature"];
    if (!verifyIncomingSignature(callbackSecret, rawBody, Array.isArray(signature) ? signature[0] : signature)) {
      res.writeHead(401, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ error: "Invalid HMAC signature." }));
      return null;
    }
    try {
      return JSON.parse(rawBody);
    } catch {
      res.writeHead(400, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ error: "Invalid JSON body." }));
      return null;
    }
  };

  let heartbeatExtraProvider = null;

  const setHeartbeatExtraProvider = (fn) => {
    heartbeatExtraProvider = typeof fn === "function" ? fn : null;
  };

  const sendHeartbeat = async (statusOverride) => {
    if (!supabaseClient.supabaseUrl || !callbackSecret) return;
    const status = statusOverride ?? (shuttingDown ? "draining" : activeTasks.size > 0 ? "busy" : "online");
    const extras = heartbeatExtraProvider ? await Promise.resolve(heartbeatExtraProvider()).catch(() => ({})) : {};
    const extraCapabilities = extras?.capabilities && typeof extras.capabilities === "object" ? extras.capabilities : {};
    try {
      await supabaseClient.emitCallback({
        worker_heartbeat: {
          name: workerName,
          worker_kind: workerKind,
          status,
          endpoint_url: currentEndpointUrl,
          antigravity_identity: extras?.antigravity_identity ?? undefined,
          reconcile_live_windows: Boolean(extras?.reconcile_live_windows),
          workspaces: Array.isArray(extras?.workspaces) ? extras.workspaces : undefined,
          capabilities: {
            providers: ["AntigravitySDKProvider", "GeminiProvider"],
            runner: process.platform === "win32" || process.env.ANTIGRAVITY_RUNNER ? (process.env.ANTIGRAVITY_RUNNER || "acp") : "acp",
            platform: process.platform,
            active_tasks: activeTasks.size,
            node_version: process.version,
            ...extraCapabilities,
          },
        },
      });
    } catch (err) {
      console.error("[worker-heartbeat] failed:", err.message);
    }
  };

  const setEndpointUrl = (nextUrl) => {
    currentEndpointUrl = nextUrl ? String(nextUrl).trim() : null;
  };

  const server = http.createServer(async (req, res) => {
    const urlPath = (req.url || "/").split("?")[0];

    if (req.method === "GET" && urlPath === "/health") {
      res.writeHead(shuttingDown ? 503 : 200, { "Content-Type": "application/json" });
      res.end(
        JSON.stringify({
          ok: !shuttingDown,
          workerName,
          status: shuttingDown ? "draining" : "online",
          activeTasks: Array.from(activeTasks.keys()),
        }),
      );
      return;
    }

    if (req.method === "POST" && urlPath === "/dispatch") {
      if (shuttingDown) {
        res.writeHead(503, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ error: "Worker is shutting down." }));
        return;
      }

      const payload = await readVerifiedJson(req, res);
      if (!payload) return;

      const taskId = String(payload.task_id || "");
      const action = String(payload.action || "start");
      if (!taskId) {
        res.writeHead(400, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ error: "task_id is required." }));
        return;
      }

      if (!launchTask(taskId, action, payload.pr_title ?? null, payload.pr_body ?? null)) {
        res.writeHead(409, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ error: `Task ${taskId} is already executing on this worker.` }));
        return;
      }

      void sendHeartbeat();
      res.writeHead(202, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ accepted: true, task_id: taskId, action, workerName }));
      return;
    }

    if (req.method === "POST" && urlPath === "/permission-decision") {
      const payload = await readVerifiedJson(req, res);
      if (!payload) return;
      const permId = String(payload.permission_request_id || "");
      if (!permId) {
        res.writeHead(400, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ error: "permission_request_id is required." }));
        return;
      }
      const delivered = permissionBroker.deliver(permId, {
        task_id: payload.task_id ?? null,
        window_id: payload.window_id ?? null,
        acp_session_id: payload.acp_session_id ?? null,
        decision: payload.decision,
        decision_option_id: payload.decision_option_id,
      });
      if (!delivered) {
        res.writeHead(409, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ delivered: false, error: "Permission routing context mismatch." }));
        return;
      }
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ delivered: true, permission_request_id: permId }));
      return;
    }

    if (req.method === "POST" && urlPath === "/task-control") {
      const payload = await readVerifiedJson(req, res);
      if (!payload) return;
      const taskId = String(payload.task_id || "");
      const control = String(payload.control || "");
      if (control === "pause" || control === "cancel") {
        taskControlRegistry.get(taskId)?.cancelCurrentTurn?.();
      }
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ ok: true, task_id: taskId, control }));
      return;
    }

    res.writeHead(404, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: "Not found" }));
  });

  const gracefulShutdown = async () => {
    shuttingDown = true;
    if (idleTimer) clearInterval(idleTimer);
    await sendHeartbeat("offline");
    await Promise.allSettled(Array.from(activeTasks.values()));
    server.close();
  };

  if (idleShutdownMinutes > 0) {
    idleTimer = setInterval(() => {
      if (!shuttingDown && activeTasks.size === 0 && Date.now() - lastActivityMs >= idleShutdownMinutes * 60_000) {
        console.log(`[worker-server] idle for ${idleShutdownMinutes}m; shutting down compute cleanly.`);
        void gracefulShutdown();
      }
    }, Math.min(30_000, idleShutdownMinutes * 15_000));
    idleTimer.unref?.();
  }

  return {
    server,
    sendHeartbeat,
    setEndpointUrl,
    setHeartbeatExtraProvider,
    gracefulShutdown,
    recoverInterruptedTasks,
    pollQueuedTasks,
    permissionBroker,
    activeTasks,
    activeSessionRegistry,
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const port = Number(process.env.PORT || 8080);
  const host = process.env.HOST || "0.0.0.0";
  const { server, sendHeartbeat, gracefulShutdown, recoverInterruptedTasks } = createWorkerServer();

  server.listen(port, host, () => {
    console.log(`SparkFlow persistent worker listening on ${host}:${port}`);
    void sendHeartbeat("online");
    void recoverInterruptedTasks();
  });

  const timer = setInterval(() => void sendHeartbeat(), 60_000);
  timer.unref?.();

  for (const sig of ["SIGTERM", "SIGINT"]) {
    process.on(sig, () => {
      clearInterval(timer);
      void gracefulShutdown().then(() => process.exit(0));
    });
  }
}
