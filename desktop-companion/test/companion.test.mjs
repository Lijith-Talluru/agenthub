import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import {
  backupLocalBranchAndTrackCloud,
  confirmAndCloneRepository,
  inspectRepositorySyncState,
  runGit,
  safeBidirectionalSync,
} from "../src/git-sync.mjs";
import { AgentHubCompanionDaemon } from "../src/companion-daemon.mjs";

async function initGitIdentity(cwd) {
  await runGit(["config", "user.name", "Test User"], { cwd });
  await runGit(["config", "user.email", "test@example.com"], { cwd });
}

test("Desktop Companion clones only with confirmed absolute folder, protects dirty work, pulls cloud updates, and detects real conflicts", async () => {
  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-companion-test-"));
  const bareRemote = path.join(sandbox, "remote.git");
  const cloudWork = path.join(sandbox, "cloud-work");
  const laptopPath = path.join(sandbox, "laptop-checkout");
  const stateDir = path.join(sandbox, "state");
  let daemon = null;

  try {
    // 1. Setup bare GitHub-like remote + initial main commit
    await fs.mkdir(bareRemote, { recursive: true });
    await runGit(["init", "--bare", "--initial-branch=main", bareRemote]);
    await runGit(["clone", bareRemote, cloudWork]);
    await initGitIdentity(cloudWork);
    await fs.writeFile(path.join(cloudWork, "README.md"), "# Demo Project\n", "utf8");
    await fs.writeFile(path.join(cloudWork, "app.js"), "console.log('v1');\n", "utf8");
    await runGit(["add", "."], { cwd: cloudWork });
    await runGit(["commit", "-m", "initial commit"], { cwd: cloudWork });
    await runGit(["push", "-u", "origin", "main"], { cwd: cloudWork });

    // 2. Reject unconfirmed / relative destination path
    await assert.rejects(
      () => confirmAndCloneRepository({ cloneUrl: bareRemote, destinationFolder: "relative/path" }),
      /absolute destination folder/,
    );

    // 3. Confirmed clone into laptop folder works cleanly
    const syncReports = [];
    const cloneUpdates = [];
    const fakeClient = {
      isAuthenticated: true,
      session: { user_id: "u-1", email: "dev@example.com" },
      async listPendingCloneRequests() {
        return [
          {
            id: "req-1",
            workspace_profile_id: "prof-1",
            repository_id: "repo-1",
            repo_full_name: "dev/demo-project",
            clone_url: bareRemote,
            default_branch: "main",
            target_folder_suggestion: "demo-project",
          },
        ];
      },
      async updateCloneRequest(id, updates) {
        cloneUpdates.push({ id, updates });
        return updates;
      },
      async reportSyncEvent(event) {
        syncReports.push(event);
        return event;
      },
    };

    daemon = new AgentHubCompanionDaemon({ client: fakeClient, stateDir, enableFsWatch: false });
    await daemon.init();
    const pending = await daemon.refreshPendingClones();
    assert.equal(pending.length, 1);

    const cloned = await daemon.confirmCloneRequest({
      request: pending[0],
      destinationFolder: laptopPath,
    });
    assert.equal(cloned.localPath, laptopPath);
    assert.equal(cloneUpdates.some((u) => u.updates.status === "CLONED"), true);
    assert.equal(syncReports.at(-1).sync_status, "SYNCED");

    // 4. Cloud advances ahead while laptop has UNCOMMITTED dirty edit -> NEVER overwrite local file
    await fs.writeFile(path.join(cloudWork, "cloud-only.txt"), "from cloud\n", "utf8");
    await runGit(["add", "."], { cwd: cloudWork });
    await runGit(["commit", "-m", "cloud feature"], { cwd: cloudWork });
    await runGit(["push", "origin", "main"], { cwd: cloudWork });

    await fs.writeFile(path.join(laptopPath, "app.js"), "console.log('unsaved laptop draft');\n", "utf8");
    const dirtySync = await safeBidirectionalSync({ localPath: laptopPath, branch: "main" });
    assert.equal(dirtySync.syncStatus, "DIRTY_UNCOMMITTED");
    assert.equal(dirtySync.actionTaken, "none");
    assert.equal(
      await fs.readFile(path.join(laptopPath, "app.js"), "utf8"),
      "console.log('unsaved laptop draft');\n",
    );

    // 5. Commit/discard local draft cleanly -> CLOUD_AHEAD fast-forwards seamlessly
    await initGitIdentity(laptopPath);
    await runGit(["checkout", "--", "app.js"], { cwd: laptopPath });
    const ffSync = await safeBidirectionalSync({ localPath: laptopPath, branch: "main" });
    assert.equal(ffSync.syncStatus, "SYNCED");
    assert.equal(ffSync.actionTaken, "pulled_cloud_ff");
    assert.equal((await fs.readFile(path.join(laptopPath, "cloud-only.txt"), "utf8")).trim(), "from cloud");

    // 6. Real conflict detection when both cloud & laptop commit conflicting edits to app.js
    await fs.writeFile(path.join(cloudWork, "app.js"), "console.log('cloud change');\n", "utf8");
    await runGit(["add", "app.js"], { cwd: cloudWork });
    await runGit(["commit", "-m", "cloud app.js edit"], { cwd: cloudWork });
    await runGit(["push", "origin", "main"], { cwd: cloudWork });

    await fs.writeFile(path.join(laptopPath, "app.js"), "console.log('laptop competing edit');\n", "utf8");
    await runGit(["add", "app.js"], { cwd: laptopPath });
    await runGit(["commit", "-m", "laptop app.js edit"], { cwd: laptopPath });

    const conflictSync = await safeBidirectionalSync({ localPath: laptopPath, branch: "main" });
    assert.equal(conflictSync.syncStatus, "CONFLICT");
    assert.equal(conflictSync.conflictFiles.includes("app.js"), true);
    assert.equal(conflictSync.actionTaken, "none");

    // 7. Non-destructive conflict backup creates backup branch & preserves local commit
    const recovery = await backupLocalBranchAndTrackCloud({ localPath: laptopPath, branch: "main" });
    assert.match(recovery.backupBranch, /^backup\/local-main-/);
    assert.equal((await fs.readFile(path.join(laptopPath, "app.js"), "utf8")).trim(), "console.log('cloud change');");

    const inspectState = await inspectRepositorySyncState({ localPath: laptopPath, fetchRemote: false });
    assert.equal(inspectState.isDirty, false);
  } finally {
    daemon?.stop();
    await fs.rm(sandbox, { recursive: true, force: true }).catch(() => {});
  }
});

test("Desktop Companion handles new, modified, deleted, renamed files, network interruption, and restart queue recovery", async () => {
  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "sparkflow-sync-scenarios-"));
  const bareRemote = path.join(sandbox, "remote.git");
  const cloudWork = path.join(sandbox, "cloud-work");
  const laptopPath = path.join(sandbox, "laptop-checkout");
  const stateDir = path.join(sandbox, "state");
  let daemon1 = null;
  let daemon2 = null;

  try {
    await fs.mkdir(bareRemote, { recursive: true });
    await runGit(["init", "--bare", "--initial-branch=main", bareRemote]);
    await runGit(["clone", bareRemote, cloudWork]);
    await initGitIdentity(cloudWork);
    await fs.writeFile(path.join(cloudWork, "keep.txt"), "v1\n", "utf8");
    await fs.writeFile(path.join(cloudWork, "old-name.txt"), "rename me\n", "utf8");
    await fs.writeFile(path.join(cloudWork, "remove-me.txt"), "delete me\n", "utf8");
    await runGit(["add", "."], { cwd: cloudWork });
    await runGit(["commit", "-m", "base files"], { cwd: cloudWork });
    await runGit(["push", "-u", "origin", "main"], { cwd: cloudWork });

    await confirmAndCloneRepository({ cloneUrl: bareRemote, destinationFolder: laptopPath, branch: "main" });
    await initGitIdentity(laptopPath);

    // 1. Cloud creates new file, modifies file, renames file, deletes file -> laptop pulls safely
    await fs.writeFile(path.join(cloudWork, "added.txt"), "new file\n", "utf8");
    await fs.writeFile(path.join(cloudWork, "keep.txt"), "v2\n", "utf8");
    await runGit(["mv", "old-name.txt", "renamed.txt"], { cwd: cloudWork });
    await runGit(["rm", "remove-me.txt"], { cwd: cloudWork });
    await runGit(["add", "."], { cwd: cloudWork });
    await runGit(["commit", "-m", "cloud add/modify/rename/delete"], { cwd: cloudWork });
    await runGit(["push", "origin", "main"], { cwd: cloudWork });

    const pulled = await safeBidirectionalSync({ localPath: laptopPath, branch: "main" });
    assert.equal(pulled.syncStatus, "SYNCED");
    assert.equal(pulled.actionTaken, "pulled_cloud_ff");
    assert.equal((await fs.readFile(path.join(laptopPath, "added.txt"), "utf8")).trim(), "new file");
    assert.equal((await fs.readFile(path.join(laptopPath, "keep.txt"), "utf8")).trim(), "v2");
    assert.equal((await fs.readFile(path.join(laptopPath, "renamed.txt"), "utf8")).trim(), "rename me");
    await assert.rejects(() => fs.access(path.join(laptopPath, "old-name.txt")));
    await assert.rejects(() => fs.access(path.join(laptopPath, "remove-me.txt")));

    // 2. Laptop makes clean local commit -> LOCAL_AHEAD detected & pushed when authorized
    await fs.writeFile(path.join(laptopPath, "laptop-added.txt"), "from laptop\n", "utf8");
    await runGit(["add", "laptop-added.txt"], { cwd: laptopPath });
    await runGit(["commit", "-m", "local addition"], { cwd: laptopPath });
    const aheadOnly = await safeBidirectionalSync({ localPath: laptopPath, branch: "main", allowPushLocal: false });
    assert.equal(aheadOnly.syncStatus, "LOCAL_AHEAD");
    const pushedLocal = await safeBidirectionalSync({ localPath: laptopPath, branch: "main", allowPushLocal: true });
    assert.equal(pushedLocal.syncStatus, "SYNCED");
    assert.equal(pushedLocal.actionTaken, "pushed_local");

    // 3. Network outage + restart recovery: reportSyncEvent throws offline -> queued to watches.json -> flushed on daemon2 restart
    let online = false;
    const flushedEvents = [];
    const flakyClient = {
      isAuthenticated: true,
      session: { user_id: "u-sync", email: "spark@example.com" },
      async listPendingCloneRequests() { return []; },
      async reportSyncEvent(evt) {
        if (!online) throw new Error("Network down");
        flushedEvents.push(evt);
        return evt;
      },
    };

    daemon1 = new AgentHubCompanionDaemon({ client: flakyClient, stateDir, enableFsWatch: false });
    await daemon1.init();
    const watch = await daemon1.registerWatch({
      repositoryId: "repo-sync-1",
      workspaceProfileId: "prof-1",
      repoFullName: "dev/spark-app",
      localPath: laptopPath,
      branch: "main",
    });
    await daemon1.syncOneWatch(watch);
    assert.equal(daemon1.pendingQueue.length, 1);
    daemon1.stop();

    // Reconnect network & restart companion daemon
    online = true;
    daemon2 = new AgentHubCompanionDaemon({ client: flakyClient, stateDir, enableFsWatch: false });
    await daemon2.init();
    const flushedCount = await daemon2.flushOfflineQueue();
    assert.equal(flushedCount, 1);
    assert.equal(daemon2.pendingQueue.length, 0);
    assert.equal(flushedEvents[0].sync_status, "SYNCED");
  } finally {
    daemon1?.stop();
    daemon2?.stop();
    await fs.rm(sandbox, { recursive: true, force: true }).catch(() => {});
  }
});
