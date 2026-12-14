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
  workerName = process.env.AGENTHUB_WORKER_NAME || `docker-${os.hostname()}`,
  callbackSecret = process.env.AGENTHUB_WORKER_CALLBACK_SECRET || process.env.AGENTHUB_TOKEN || "",
  endpointUrl = process.env.AGENTHUB_WORKER_PUBLIC_URL || null,
  idleShutdownMinutes = Number(process.env.AGENTHUB_IDLE_SHUTDOWN_MINUTES || 0),
  executeFn = executeWorkerTask,
  supabaseClient = new SupabaseWorkerClient(),
} = {}) {
  const activeTasks = new Map();
  let shuttingDown = false;
  let lastActivityMs = Date.now();
  let idleTimer = null;

  const sendHeartbeat = async (statusOverride) => {
    if (!supabaseClient.supabaseUrl || !callbackSecret) return;
    const status = statusOverride ?? (shuttingDown ? "draining" : activeTasks.size > 0 ? "busy" : "online");
    try {
      await supabaseClient.emitCallback({
        worker_heartbeat: {
          name: workerName,
          worker_kind: "docker_container",
          status,
          endpoint_url: endpointUrl,
          capabilities: {
            providers: ["AntigravitySDKProvider", "GeminiProvider"],
            active_tasks: activeTasks.size,
            node_version: process.version,
          },
        },
      });
    } catch (err) {
      console.error("[worker-heartbeat] failed:", err.message);
    }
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

      const chunks = [];
      for await (const chunk of req) chunks.push(chunk);
      const rawBody = Buffer.concat(chunks).toString("utf8");
      const signature = req.headers["x-agenthub-signature"];

      if (!verifyIncomingSignature(callbackSecret, rawBody, Array.isArray(signature) ? signature[0] : signature)) {
        res.writeHead(401, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ error: "Invalid HMAC signature." }));
        return;
      }

      let payload;
      try {
        payload = JSON.parse(rawBody);
      } catch {
        res.writeHead(400, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ error: "Invalid JSON body." }));
        return;
      }

      const taskId = String(payload.task_id || "");
      const action = String(payload.action || "start");
      if (!taskId) {
        res.writeHead(400, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ error: "task_id is required." }));
        return;
      }

      if (activeTasks.has(taskId)) {
        res.writeHead(409, { "Content-Type": "application/json" });
        res.end(JSON.stringify({ error: `Task ${taskId} is already executing on this worker.` }));
        return;
      }

      const runPromise = (async () => {
        try {
          await executeFn({
            taskId,
            action,
            prTitle: payload.pr_title ?? null,
            prBody: payload.pr_body ?? null,
            workspaceRoot: process.env.AGENTHUB_WORKSPACE_ROOT || path.join(os.tmpdir(), "agenthub-workspaces"),
            supabaseClient,
          });
        } catch (err) {
          console.error(`[worker-server] task ${taskId} failed:`, err.message);
        } finally {
          activeTasks.delete(taskId);
          lastActivityMs = Date.now();
          void sendHeartbeat();
        }
      })();

      activeTasks.set(taskId, runPromise);
      void sendHeartbeat();
      res.writeHead(202, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ accepted: true, task_id: taskId, action, workerName }));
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

  return { server, sendHeartbeat, gracefulShutdown, activeTasks };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const port = Number(process.env.PORT || 8080);
  const { server, sendHeartbeat, gracefulShutdown } = createWorkerServer();

  server.listen(port, "0.0.0.0", () => {
    console.log(`AgentHub container worker listening on :${port}`);
    void sendHeartbeat("online");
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
