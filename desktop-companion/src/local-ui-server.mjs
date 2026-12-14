import http from "node:http";
import os from "node:os";
import path from "node:path";

function escapeHtml(text) {
  return String(text ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function renderHtml({ daemon, profiles }) {
  const defaultRoot = path.join(os.homedir(), "Documents", "SparkFlowProjects");
  const pendingRows = daemon.pendingCloneRequests
    .map(
      (req) => `
      <div class="card">
        <h3>Pending Local Clone: ${escapeHtml(req.repo_full_name)}</h3>
        <p>Branch: <code>${escapeHtml(req.default_branch)}</code></p>
        <form method="POST" action="/confirm-clone">
          <input type="hidden" name="request_id" value="${escapeHtml(req.id)}" />
          <label>Confirm Local Destination Folder:</label>
          <input type="text" name="destination_folder" value="${escapeHtml(path.join(defaultRoot, req.target_folder_suggestion || "project"))}" required />
          <div class="actions">
            <button type="submit">Confirm &amp; Clone</button>
          </div>
        </form>
        <form method="POST" action="/dismiss-clone" style="margin-top:8px;">
          <input type="hidden" name="request_id" value="${escapeHtml(req.id)}" />
          <button type="submit" class="secondary">Dismiss</button>
        </form>
      </div>`,
    )
    .join("");

  const watchRows = daemon.watches
    .map((w) => {
      const st = w.lastStatus?.syncStatus ?? "PENDING";
      const conflicts = w.lastStatus?.conflictFiles ?? [];
      return `
      <div class="card">
        <h3>${escapeHtml(w.repoFullName)}</h3>
        <p>Local Path: <code>${escapeHtml(w.localPath)}</code></p>
        <p>Branch: <code>${escapeHtml(w.branch)}</code> · Status: <strong>${escapeHtml(st)}</strong></p>
        ${conflicts.length ? `<p style="color:#C85C55;">Conflicts: ${escapeHtml(conflicts.join(", "))}</p>` : ""}
        <form method="POST" action="/sync-now" style="display:inline-block;">
          <input type="hidden" name="local_path" value="${escapeHtml(w.localPath)}" />
          <button type="submit">Sync Now</button>
        </form>
        ${st === "CONFLICT" ? `<form method="POST" action="/resolve-conflict" style="display:inline-block;margin-left:8px;"><input type="hidden" name="local_path" value="${escapeHtml(w.localPath)}" /><button type="submit" class="secondary">Backup Local &amp; Inspect Cloud</button></form>` : ""}
      </div>`;
    })
    .join("");

  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>SparkFlow Desktop Companion</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; background: #FAF7F0; color: #252525; margin: 0; padding: 32px; }
    .wrap { max-width: 780px; margin: 0 auto; }
    h1 { font-size: 24px; margin-bottom: 6px; }
    .sub { color: #6E4A35; margin-bottom: 24px; font-size: 14px; }
    .card { background: #FFFFFF; border: 1px solid rgba(37,37,37,0.1); border-radius: 16px; padding: 18px; margin-bottom: 14px; box-shadow: 0 4px 12px rgba(0,0,0,0.03); }
    input[type=text] { width: 100%; box-sizing: border-box; padding: 10px 12px; border-radius: 10px; border: 1px solid #ddd; margin: 8px 0 12px; font-family: monospace; }
    button { background: #252525; color: #FFFFFF; border: none; border-radius: 999px; padding: 9px 18px; font-weight: 600; cursor: pointer; }
    button.secondary { background: #F6E5E2; color: #252525; }
    code { background: #F6E5E2; padding: 2px 6px; border-radius: 6px; }
  </style>
</head>
<body>
  <div class="wrap">
    <h1>SparkFlow Desktop Companion (Sakura Edition)</h1>
    <div class="sub">Account: ${escapeHtml(daemon.client.session?.email ?? "Signed out")} · Profiles loaded: ${profiles.length} · Offline Queue: ${daemon.pendingQueue.length}</div>
    ${pendingRows || `<div class="card"><p>No pending cloud clone requests right now.</p></div>`}
    <h2>Watched Local Repositories</h2>
    ${watchRows || `<div class="card"><p>No local folders watched yet. Create or clone a project to begin safe bidirectional sync.</p></div>`}
  </div>
</body>
</html>`;
}

async function readFormBody(req) {
  let raw = "";
  for await (const chunk of req) raw += chunk.toString("utf8");
  return Object.fromEntries(new URLSearchParams(raw));
}

export function createCompanionUIServer({ daemon }) {
  return http.createServer(async (req, res) => {
    const url = new URL(req.url || "/", "http://127.0.0.1");
    try {
      if (req.method === "GET" && url.pathname === "/api/status") {
        res.writeHead(200, { "Content-Type": "application/json" });
        res.end(
          JSON.stringify({
            authenticated: daemon.client.isAuthenticated,
            pendingCloneRequests: daemon.pendingCloneRequests,
            watches: daemon.watches,
            offlineQueueCount: daemon.pendingQueue.length,
          }),
        );
        return;
      }

      if (req.method === "GET" && url.pathname === "/") {
        const profiles = daemon.client.isAuthenticated ? await daemon.client.listWorkspaceProfiles().catch(() => []) : [];
        res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
        res.end(renderHtml({ daemon, profiles }));
        return;
      }

      if (req.method === "POST" && url.pathname === "/confirm-clone") {
        const form = await readFormBody(req);
        const match = daemon.pendingCloneRequests.find((r) => r.id === form.request_id);
        if (match && form.destination_folder) {
          await daemon.confirmCloneRequest({ request: match, destinationFolder: form.destination_folder.trim() });
        }
        res.writeHead(303, { Location: "/" });
        res.end();
        return;
      }

      if (req.method === "POST" && url.pathname === "/dismiss-clone") {
        const form = await readFormBody(req);
        if (form.request_id) await daemon.dismissCloneRequest(form.request_id);
        res.writeHead(303, { Location: "/" });
        res.end();
        return;
      }

      if (req.method === "POST" && url.pathname === "/sync-now") {
        const form = await readFormBody(req);
        const watch = daemon.watches.find((w) => w.localPath === form.local_path);
        if (watch) await daemon.syncOneWatch(watch);
        res.writeHead(303, { Location: "/" });
        res.end();
        return;
      }

      if (req.method === "POST" && url.pathname === "/resolve-conflict") {
        const form = await readFormBody(req);
        if (form.local_path) await daemon.resolveConflictWithBackupBranch(form.local_path);
        res.writeHead(303, { Location: "/" });
        res.end();
        return;
      }

      res.writeHead(404);
      res.end("Not found");
    } catch (err) {
      res.writeHead(500, { "Content-Type": "text/plain" });
      res.end(String(err?.message ?? err));
    }
  });
}
