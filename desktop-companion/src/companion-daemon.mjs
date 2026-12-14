import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { loadWatches, saveWatches } from "./auth-store.mjs";
import {
  backupLocalBranchAndTrackCloud,
  confirmAndCloneRepository,
  safeBidirectionalSync,
} from "./git-sync.mjs";

export class AgentHubCompanionDaemon {
  constructor({
    client,
    stateDir = undefined,
    deviceId = os.hostname(),
    deviceName = `${os.hostname()} (${process.platform})`,
    activeProfileId = null,
    pollIntervalMs = 15_000,
    allowAutoPushLocal = false,
    enableFsWatch = true,
  } = {}) {
    this.client = client;
    this.stateDir = stateDir;
    this.deviceId = deviceId;
    this.deviceName = deviceName;
    this.activeProfileId = activeProfileId;
    this.pollIntervalMs = pollIntervalMs;
    this.allowAutoPushLocal = allowAutoPushLocal;
    this.enableFsWatch = enableFsWatch;
    this.watches = [];
    this.pendingQueue = [];
    this.pendingCloneRequests = [];
    this.watchers = new Map();
    this.syncInFlight = new Map();
    this.timer = null;
    this.debounceTimers = new Map();
  }

  async init() {
    const store = await loadWatches(this.stateDir);
    this.watches = store.watches;
    this.pendingQueue = store.pendingQueue;
    for (const watch of this.watches) {
      this._attachFsWatcher(watch);
    }
  }

  async persistState() {
    await saveWatches({ watches: this.watches, pendingQueue: this.pendingQueue }, this.stateDir);
  }

  _attachFsWatcher(watch) {
    if (!this.enableFsWatch) return;
    if (this.watchers.has(watch.localPath)) return;
    if (!fs.existsSync(watch.localPath)) return;
    try {
      const watcher = fs.watch(watch.localPath, { recursive: true }, (_eventType, filename) => {
        if (filename && (filename.startsWith(".git") || filename.includes(`${path.sep}.git`))) return;
        clearTimeout(this.debounceTimers.get(watch.localPath));
        const t = setTimeout(() => {
          this.syncOneWatch(watch).catch(() => {});
        }, 1200);
        this.debounceTimers.set(watch.localPath, t);
      });
      this.watchers.set(watch.localPath, watcher);
    } catch {
      // Fallback gracefully to interval polling if platform watch limit is reached
    }
  }

  async registerWatch({ repositoryId, workspaceProfileId, repoFullName, localPath, branch = "main" }) {
    const existingIdx = this.watches.findIndex((w) => w.localPath === localPath);
    const entry = {
      repositoryId,
      workspaceProfileId: workspaceProfileId ?? this.activeProfileId,
      repoFullName,
      localPath,
      branch,
      lastStatus: null,
      addedAt: new Date().toISOString(),
    };
    if (existingIdx >= 0) {
      this.watches[existingIdx] = { ...this.watches[existingIdx], ...entry };
    } else {
      this.watches.push(entry);
    }
    await this.persistState();
    this._attachFsWatcher(entry);
    return entry;
  }

  async confirmCloneRequest({ request, destinationFolder, accessToken = null }) {
    if (!this.client.isAuthenticated) {
      throw new Error("Sign in to SparkFlow before confirming local clones.");
    }
    await this.client.updateCloneRequest(request.id, {
      status: "CONFIRMED",
      local_path: destinationFolder,
      companion_device_id: this.deviceId,
    });

    try {
      const cloned = await confirmAndCloneRepository({
        cloneUrl: request.clone_url,
        destinationFolder,
        branch: request.default_branch || "main",
        accessToken,
      });

      await this.client.updateCloneRequest(request.id, {
        status: "CLONED",
        local_path: cloned.localPath,
        companion_device_id: this.deviceId,
        error_message: null,
      });

      const watch = await this.registerWatch({
        repositoryId: request.repository_id,
        workspaceProfileId: request.workspace_profile_id,
        repoFullName: request.repo_full_name,
        localPath: cloned.localPath,
        branch: cloned.branch,
      });

      await this.syncOneWatch(watch);
      await this.refreshPendingClones();
      return cloned;
    } catch (err) {
      await this.client.updateCloneRequest(request.id, {
        status: "FAILED",
        error_message: err.message,
      }).catch(() => {});
      throw err;
    }
  }

  async dismissCloneRequest(requestId) {
    await this.client.updateCloneRequest(requestId, { status: "DISMISSED" });
    await this.refreshPendingClones();
  }

  async resolveConflictWithBackupBranch(localPath) {
    const watch = this.watches.find((w) => w.localPath === localPath);
    if (!watch) throw new Error("Watched repository not found.");
    const recovery = await backupLocalBranchAndTrackCloud({ localPath, branch: watch.branch });
    await this.syncOneWatch(watch);
    return recovery;
  }

  async refreshPendingClones() {
    if (!this.client.isAuthenticated) return [];
    this.pendingCloneRequests = await this.client.listPendingCloneRequests(this.activeProfileId);
    return this.pendingCloneRequests;
  }

  async syncOneWatch(watch) {
    if (!fs.existsSync(watch.localPath)) {
      return { syncStatus: "OFFLINE", actionTaken: "none" };
    }
    const existing = this.syncInFlight.get(watch.localPath);
    if (existing) return existing;

    const job = (async () => {
      const result = await safeBidirectionalSync({
        localPath: watch.localPath,
        branch: watch.branch,
        allowPushLocal: this.allowAutoPushLocal,
      });
      watch.lastStatus = result;
      watch.lastCheckedAt = new Date().toISOString();

      const syncEventPayload = {
        workspace_profile_id: watch.workspaceProfileId ?? null,
        repository_id: watch.repositoryId,
        device_id: this.deviceId,
        device_name: this.deviceName,
        local_path: watch.localPath,
        branch: result.branch || watch.branch,
        last_cloud_sha: result.remoteSha,
        last_local_sha: result.localSha,
        conflict_files: result.conflictFiles ?? [],
        sync_status: result.syncStatus,
        last_error: null,
      };

      if (this.client.isAuthenticated && result.syncStatus !== "OFFLINE") {
        try {
          await this.client.reportSyncEvent(syncEventPayload);
        } catch {
          this._queueOfflineEvent(syncEventPayload);
        }
      } else {
        this._queueOfflineEvent(syncEventPayload);
      }

      await this.persistState();
      return result;
    })();

    this.syncInFlight.set(watch.localPath, job);
    try {
      return await job;
    } finally {
      this.syncInFlight.delete(watch.localPath);
    }
  }

  _queueOfflineEvent(payload) {
    const idx = this.pendingQueue.findIndex(
      (q) => q.repository_id === payload.repository_id && q.device_id === payload.device_id,
    );
    if (idx >= 0) this.pendingQueue[idx] = payload;
    else this.pendingQueue.push(payload);
  }

  async flushOfflineQueue() {
    if (!this.client.isAuthenticated || this.pendingQueue.length === 0) return 0;
    const remaining = [];
    let flushed = 0;
    for (const item of this.pendingQueue) {
      try {
        await this.client.reportSyncEvent(item);
        flushed += 1;
      } catch {
        remaining.push(item);
      }
    }
    this.pendingQueue = remaining;
    await this.persistState();
    return flushed;
  }

  async tick() {
    await this.flushOfflineQueue().catch(() => 0);
    await this.refreshPendingClones().catch(() => []);
    for (const watch of this.watches) {
      if (!this.activeProfileId || !watch.workspaceProfileId || watch.workspaceProfileId === this.activeProfileId) {
        await this.syncOneWatch(watch).catch(() => {});
      }
    }
  }

  start() {
    if (this.timer) return;
    this.tick().catch(() => {});
    this.timer = setInterval(() => {
      this.tick().catch(() => {});
    }, this.pollIntervalMs);
  }

  stop() {
    if (this.timer) {
      clearInterval(this.timer);
      this.timer = null;
    }
    for (const w of this.watchers.values()) {
      try { w.close(); } catch {}
    }
    this.watchers.clear();
    for (const t of this.debounceTimers.values()) clearTimeout(t);
    this.debounceTimers.clear();
  }
}
