import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import crypto from "node:crypto";
import { pathToFileURL } from "node:url";
import { createCodingProvider } from "./providers/index.mjs";
import { computeStableWindowId } from "./local-workspace-monitor.mjs";
import {
  applyEditsSafely,
  detectFrameworkAndCommands,
  listRepoFiles,
  loadProjectInstructions,
} from "./project-inspector.mjs";
import {
  collectLocalWorkspaceChanges,
  collectWorkingTreeChanges,
  commitWorkingTree,
  prepareIsolatedWorkspace,
  pushFeatureBranch,
  rollbackFeatureBranch,
} from "./git-workspace.mjs";
import { createGitHubPullRequest, mintGitHubInstallationToken } from "./github-app.mjs";
import { runVerificationPipeline } from "./command-runner.mjs";
import { publishPreviewBuild } from "./preview-publisher.mjs";
import { SupabaseWorkerClient } from "./supabase-client.mjs";

export async function executeWorkerTask({
  taskId,
  action = "start",
  prTitle = null,
  prBody = null,
  workspaceRoot = process.env.AGENTHUB_WORKSPACE_ROOT || path.join(os.tmpdir(), "agenthub-workspaces"),
  supabaseClient = new SupabaseWorkerClient(),
  providerFactory = createCodingProvider,
  mintTokenFn = mintGitHubInstallationToken,
  createPrFn = createGitHubPullRequest,
  verifyFn = runVerificationPipeline,
  previewFn = publishPreviewBuild,
  permissionBroker = null,
  taskControlRegistry = null,
  activeSessionRegistry = null,
  workspaceOps = {
    prepareIsolatedWorkspace,
    collectWorkingTreeChanges,
    commitWorkingTree,
    pushFeatureBranch,
    rollbackFeatureBranch,
  },
} = {}) {
  if (!taskId) {
    throw new Error("AGENTHUB_TASK_ID is required.");
  }

  const secretRedactionList = [];
  let workspaceDir = null;
  let isolatedHome = null;
  let persistWorkspace = false;

  const log = async (stage, severity, message, entryKind = "log", metadata = {}) => {
    await supabaseClient.emitCallback(
      {
        task_id: taskId,
        logs: [{ stage, severity, entry_kind: entryKind, metadata, message }],
      },
      secretRedactionList,
    );
  };

  const abortIfCancelled = async () => {
    if (await supabaseClient.isCancellationRequested(taskId)) {
      await supabaseClient.emitCallback(
        {
          task_id: taskId,
          status: "CANCELLED",
          logs: [{ stage: "CANCELLED", severity: "WARN", message: "Worker stopped due to user cancellation." }],
        },
        secretRedactionList,
      );
      return true;
    }
    return false;
  };

  try {
    // 1. Receive task securely
    const bundle = await supabaseClient.fetchTaskBundle(taskId);
    const { task, repository, localWorkspace, installation, messages, queuedPrompts, pendingPermissions, projectMemory, antigravityCredentials, githubToken } = bundle;
    if (antigravityCredentials?.secret) secretRedactionList.push(String(antigravityCredentials.secret));
    const localTargetPath = task.local_workspace_path || localWorkspace?.workspace_path || null;
    const resolvedWindowId =
      task.window_id ||
      localWorkspace?.window_id ||
      (localTargetPath ? computeStableWindowId({ workspacePath: localTargetPath }) : null);
    const hasRemoteRepo = Boolean(repository && (repository.clone_url || (repository.owner && repository.name)));
    const isDirectLocalWorkspace = Boolean(localTargetPath && (!hasRemoteRepo || action === "start" || task.execution_target === "container_worker"));
    persistWorkspace =
      isDirectLocalWorkspace ||
      process.env.AGENTHUB_PERSIST_WORKSPACES === "true" ||
      antigravityCredentials?.auth_mode === "agy_cli_session" ||
      Boolean(task.acp_cwd);
    isolatedHome = path.join(workspaceRoot, ".auth-home", taskId);

    if (await abortIfCancelled()) return { status: "CANCELLED" };

    // 2. Resolve isolated per-profile GitHub token (encrypted profile token -> GitHub App installation -> server fallback)
    let accessToken = null;
    if (githubToken) {
      accessToken = githubToken;
    } else if (installation?.github_installation_id) {
      accessToken = await mintTokenFn({ installationId: installation.github_installation_id });
    } else if (!task.workspace_profile_id && (process.env.GITHUB_REPO_TOKEN || process.env.GITHUB_WORKER_DISPATCH_TOKEN || process.env.AGENTHUB_TOKEN)) {
      accessToken = process.env.GITHUB_REPO_TOKEN || process.env.GITHUB_WORKER_DISPATCH_TOKEN || process.env.AGENTHUB_TOKEN;
    }
    if (accessToken) secretRedactionList.push(accessToken);

    const cloneUrl = hasRemoteRepo
      ? (repository.clone_url ?? `https://github.com/${repository.owner}/${repository.name}.git`)
      : null;

    await supabaseClient.emitCallback(
      {
        task_id: taskId,
        status: "STARTING",
        progress: 0.12,
        logs: [{ stage: "STARTING", severity: "STEP", message: `Worker started (${action}) in ${localTargetPath ? "local Windows workspace" : "isolated environment"}.` }],
      },
      secretRedactionList,
    );

    if (await abortIfCancelled()) return { status: "CANCELLED" };

    // 3. Prepare workspace + branch (either direct local workspace or isolated GitHub clone)
    await supabaseClient.emitCallback(
      {
        task_id: taskId,
        status: "CLONING",
        progress: 0.24,
        logs: [{ stage: "CLONING", severity: "STEP", message: localTargetPath && !hasRemoteRepo ? `Opening local workspace ${localTargetPath}` : `Preparing ${task.repository_name} on branch ${task.feature_branch}` }],
      },
      secretRedactionList,
    );

    const isRevisionOrPush = ["revise", "retry", "recover", "answer_question", "rollback", "push", "create_pr"].includes(action);
    let prep = { workspaceDir: null, baseSha: null, mergeBaseSha: null, checkedOutExisting: false };
    if (isDirectLocalWorkspace && localTargetPath && !hasRemoteRepo) {
      const resolvedLocal = path.resolve(localTargetPath);
      const stat = await fs.stat(resolvedLocal).catch(() => null);
      if (!stat || !stat.isDirectory()) {
        throw new Error(`Local workspace directory not found on host: ${resolvedLocal}`);
      }
      prep.workspaceDir = resolvedLocal;
      workspaceDir = resolvedLocal;
    } else {
      if (!cloneUrl) {
        throw new Error("Task has neither a GitHub repository clone URL nor a local workspace path.");
      }
      prep = await workspaceOps.prepareIsolatedWorkspace({
        workspaceRoot,
        taskId,
        cloneUrl,
        baseBranch: task.base_branch,
        featureBranch: task.feature_branch,
        isRevision: isRevisionOrPush,
        preserveExistingWorkspace: persistWorkspace,
        accessToken,
      });
      workspaceDir = prep.workspaceDir;
    }

    if (action === "rollback") {
      const rb = await (workspaceOps.rollbackFeatureBranch ?? rollbackFeatureBranch)({
        workspaceDir,
        cloneUrl,
        featureBranch: task.feature_branch,
        baseBranch: task.base_branch,
        accessToken,
      });
      await supabaseClient.emitCallback(
        {
          task_id: taskId,
          status: "REVIEW_REQUIRED",
          progress: 0.78,
          rollback_commit_sha: rb.rollbackCommitSha,
          last_checkpoint_stage: "ROLLED_BACK",
          logs: [{ stage: "REVIEW_REQUIRED", severity: "PASS", message: `Safely reverted latest commit on ${task.feature_branch} (${rb.rollbackCommitSha}).` }],
        },
        secretRedactionList,
      );
      return { status: "REVIEW_REQUIRED", rollbackCommitSha: rb.rollbackCommitSha };
    }

    // Handle Push & PR creation actions explicitly
    if (action === "push") {
      if (!cloneUrl) throw new Error("Connect a GitHub repository before pushing feature branches.");
      await supabaseClient.emitCallback({ task_id: taskId, status: "PUSHING", progress: 0.90 }, secretRedactionList);
      const pushRes = await workspaceOps.pushFeatureBranch({
        workspaceDir,
        cloneUrl,
        featureBranch: task.feature_branch,
        baseBranch: task.base_branch,
        accessToken,
      });
      await supabaseClient.emitCallback(
        {
          task_id: taskId,
          status: "PUSHING",
          progress: 0.95,
          commit_sha: pushRes.commitSha,
          logs: [{ stage: "PUSHING", severity: "PASS", message: `Pushed ${pushRes.commitSha} to ${task.feature_branch}. Main branch untouched.` }],
        },
        secretRedactionList,
      );
      return { status: "PUSHING", commitSha: pushRes.commitSha };
    }

    if (action === "create_pr") {
      if (!hasRemoteRepo || !accessToken) throw new Error("GitHub connection is required to create a Pull Request.");
      const pr = await createPrFn({
        owner: repository.owner,
        repo: repository.name,
        head: task.feature_branch,
        base: task.base_branch,
        title: prTitle || task.title,
        body: prBody || `Automated PR created by AgentHub (${task.provider_kind}).`,
        token: accessToken,
      });
      await supabaseClient.emitCallback(
        {
          task_id: taskId,
          status: "PR_CREATED",
          progress: 0.98,
          pull_request_number: pr.number,
          pull_request_url: pr.html_url,
          logs: [{ stage: "PR_CREATED", severity: "PASS", message: `Created GitHub PR #${pr.number}` }],
        },
        secretRedactionList,
      );
      await supabaseClient.emitCallback(
        {
          task_id: taskId,
          status: "COMPLETED",
          progress: 1.0,
        },
        secretRedactionList,
      );
      return { status: "COMPLETED", pr };
    }

    if (await abortIfCancelled()) return { status: "CANCELLED" };

    // 4. Load project instructions, persistent project memory, repo file list, and framework detection
    const [repoFiles, rawInstructionsText, frameworkInfo] = await Promise.all([
      listRepoFiles(workspaceDir),
      loadProjectInstructions(workspaceDir),
      detectFrameworkAndCommands(workspaceDir),
    ]);

    const resolvedActiveWindowId = resolvedWindowId || computeStableWindowId({ workspacePath: workspaceDir });
    if (workspaceDir && activeSessionRegistry) {
      activeSessionRegistry.set(taskId, {
        taskId,
        workspacePath: workspaceDir,
        windowId: resolvedActiveWindowId,
        acpSessionId: task.antigravity_session_id ?? null,
      });
    }

    const memorySection = projectMemory
      ? [
          "--- Persistent Project Memory ---",
          projectMemory.summary ? `Summary: ${projectMemory.summary}` : "",
          projectMemory.conventions ? `Conventions: ${projectMemory.conventions}` : "",
          Array.isArray(projectMemory.recent_decisions) && projectMemory.recent_decisions.length > 0
            ? `Recent Decisions:\n- ${projectMemory.recent_decisions.join("\n- ")}`
            : "",
        ].filter(Boolean).join("\n")
      : "";

    const instructionsText = [memorySection, rawInstructionsText].filter(Boolean).join("\n\n");

    // 5. Execute primary/selected AI coding provider (default: AntigravitySDKProvider)
    let activeProviderKind = task.provider_kind || "AntigravitySDKProvider";
    let activeModel =
      task.selected_model ||
      (activeProviderKind === "AntigravitySDKProvider"
        ? antigravityCredentials?.auth_mode === "agy_cli_session"
          ? "agy-pro-default"
          : "antigravity-agent-sdk-v1"
        : "gemini-2.5-pro");
    let fallbackFromProvider = null;
    let fallbackNotice = null;

    await supabaseClient.emitCallback(
      {
        task_id: taskId,
        status: "CODING",
        progress: 0.42,
        logs: [{ stage: "CODING", severity: "STEP", message: `Running ${activeProviderKind} (${activeModel})` }],
      },
      secretRedactionList,
    );

    // Track any pre-existing queued prompt IDs if woken specifically to drain queue
    const waitForPermissionDecision = async (permId) => {
      const deadline = Date.now() + 1000 * 60 * 30;
      while (Date.now() < deadline) {
        if (permissionBroker?.consumeDecision) {
          const fast = permissionBroker.consumeDecision(permId);
          if (fast) return fast;
        }
        const polled = await supabaseClient.pollPermissionDecision?.(permId).catch(() => null);
        if (polled && polled.status && polled.status !== "PENDING") {
          return { decision: polled.status, decision_option_id: polled.decision_option_id };
        }
        if (await supabaseClient.isCancellationRequested(taskId).catch(() => false)) {
          return { decision: "REJECTED", decision_option_id: "deny" };
        }
        if (permissionBroker?.waitNext) {
          await permissionBroker.waitNext(permId, 1500);
        } else {
          await new Promise((r) => setTimeout(r, 1500));
        }
      }
      return { decision: "REJECTED", decision_option_id: "deny" };
    };

    if (Array.isArray(pendingPermissions) && pendingPermissions.length > 0) {
      await log("CODING", "STEP", `Recovering ${pendingPermissions.length} pending permission request(s) before resuming Antigravity.`, "log");
      for (const pending of pendingPermissions) {
        if (pending?.id) {
          await waitForPermissionDecision(pending.id);
        }
      }
    }

    const sessionDir = path.join(workspaceRoot, ".ag-sessions");
    let provider = providerFactory(activeProviderKind, {
      authMode: antigravityCredentials?.auth_mode ?? null,
    });
    let providerResult;
    try {
      providerResult = await provider.execute({
        taskId,
        sessionDir,
        workspaceDir,
        model: activeModel,
        existingSessionId: task.antigravity_session_id ?? null,
        instructionsText,
        messages,
        repoFiles,
        frameworkInfo,
        antigravityAuth: antigravityCredentials,
        isolatedHome,
        secrets: secretRedactionList,
        onControlRegister: (ctrl) => {
          taskControlRegistry?.set(taskId, ctrl);
        },
        onSessionReady: async ({ sessionId, cwd, tier, availableModels, currentModelId }) => {
          if (activeSessionRegistry) {
            activeSessionRegistry.set(taskId, {
              taskId,
              workspacePath: cwd || workspaceDir,
              windowId: resolvedActiveWindowId,
              acpSessionId: sessionId,
            });
          }
          await supabaseClient.emitCallback(
            {
              task_id: taskId,
              window_id: resolvedActiveWindowId,
              antigravity_session_id: sessionId,
              acp_cwd: cwd,
              antigravity_tier: tier?.name ?? null,
              last_usage_snapshot: { tier, availableModels, currentModelId, capturedAt: new Date().toISOString() },
              cloud_workspace_update: {
                window_id: resolvedActiveWindowId,
                workspace_path: cwd || workspaceDir,
                current_branch: task.feature_branch,
                active_session_ids: sessionId ? [sessionId] : [],
                status: "RUNNING",
              },
            },
            secretRedactionList,
          ).catch(() => {});
        },
        onPermissionRequest: async (reqDetails) => {
          const boundSessionId = reqDetails.acp_session_id || activeSessionRegistry?.get(taskId)?.acpSessionId || task.antigravity_session_id || null;
          permissionBroker?.registerPending?.(taskId, boundSessionId);
          const cbRes = await supabaseClient.emitCallback(
            {
              task_id: taskId,
              status: "WAITING_PERMISSION",
              permission_request: {
                ...reqDetails,
                local_workspace_id: task.local_workspace_id ?? localWorkspace?.id ?? null,
                window_id: resolvedActiveWindowId,
                workspace_path: workspaceDir,
                project_name: task.repository_name || localWorkspace?.name || path.basename(workspaceDir),
                acp_session_id: boundSessionId,
              },
              logs: [
                {
                  stage: "CODING",
                  severity: "WARN",
                  entry_kind: "tool",
                  message: `Permission requested [${task.repository_name} · ${resolvedActiveWindowId}] (${reqDetails.tool_name}): ${reqDetails.command_line || reqDetails.action_title}`,
                },
              ],
            },
            secretRedactionList,
          );
          const permId = cbRes?.permission_request_id;
          if (!permId) {
            return { decision: "REJECTED", decision_option_id: "deny" };
          }
          permissionBroker?.bindRequest?.(permId, {
            task_id: taskId,
            window_id: resolvedActiveWindowId,
            acp_session_id: boundSessionId,
          });
          return waitForPermissionDecision(permId);
        },
        onNextQueuedPrompt: async () => {
          const fresh = await supabaseClient.fetchTaskBundle(taskId).catch(() => null);
          const nextPrompt = fresh?.queuedPrompts?.[0] ?? null;
          if (!nextPrompt) return null;
          await supabaseClient.emitCallback(
            {
              task_id: taskId,
              prompt_queue_update: {
                id: nextPrompt.id,
                status: "RUNNING",
                started_at: new Date().toISOString(),
              },
            },
            secretRedactionList,
          ).catch(() => {});
          return {
            id: nextPrompt.id,
            position: nextPrompt.position,
            prompt_text: nextPrompt.prompt_text,
            onCompleted: async () => {
              await supabaseClient.emitCallback(
                {
                  task_id: taskId,
                  prompt_queue_update: {
                    id: nextPrompt.id,
                    status: "COMPLETED",
                    completed_at: new Date().toISOString(),
                  },
                },
                secretRedactionList,
              ).catch(() => {});
            },
          };
        },
        onFileActivity: async (fa) => {
          await supabaseClient.emitCallback(
            {
              task_id: taskId,
              file_activity: {
                workspace_path: workspaceDir,
                file_path: fa.file_path,
                action: fa.action,
                source: fa.source || "acp",
                at: fa.at,
              },
            },
            secretRedactionList,
          ).catch(() => {});
        },
        onLog: async (severity, msg, kind = "log", metadata = {}) => log("CODING", severity, msg, kind, metadata),
      });
    } catch (primaryError) {
      const errMsg = String(primaryError?.message ?? "");
      const isAuthFailure =
        primaryError?.isAuthError === true ||
        /auth|api_key|api key|401|403|expired|unauthorized|permission|not signed in|keyring|login --status|authentication required/i.test(errMsg);
      if (isAuthFailure && activeProviderKind === "AntigravitySDKProvider") {
        await supabaseClient.emitCallback(
          {
            task_id: taskId,
            status: "FAILED",
            auth_expired: true,
            error_message: errMsg,
            logs: [{ stage: "FAILED", severity: "ERR", message: `Antigravity authentication failed: ${errMsg}` }],
          },
          secretRedactionList,
        ).catch(() => {});
        throw primaryError;
      }
      // Explicit opt-in fallback ONLY (never when Antigravity auth fails, never silent).
      if (activeProviderKind === "AntigravitySDKProvider" && task.auto_fallback_enabled === true && !isAuthFailure) {
        fallbackFromProvider = activeProviderKind;
        activeProviderKind = "GeminiProvider";
        activeModel = "gemini-2.5-pro";
        fallbackNotice = `Switched from AntigravitySDKProvider to secondary GeminiProvider (explicit auto-fallback enabled): ${primaryError.message}`;

        await supabaseClient.emitCallback(
          {
            task_id: taskId,
            provider_kind: activeProviderKind,
            fallback_from_provider: fallbackFromProvider,
            fallback_notice: fallbackNotice,
            logs: [{ stage: "CODING", severity: "WARN", message: fallbackNotice }],
          },
          secretRedactionList,
        );

        provider = providerFactory(activeProviderKind);
        providerResult = await provider.execute({
          taskId,
          sessionDir,
          workspaceDir,
          model: activeModel,
          instructionsText,
          messages,
          repoFiles,
          frameworkInfo,
          onFileActivity: async (fa) => {
          await supabaseClient.emitCallback(
            {
              task_id: taskId,
              file_activity: {
                workspace_path: workspaceDir,
                file_path: fa.file_path,
                action: fa.action,
                source: fa.source || "acp",
                at: fa.at,
              },
            },
            secretRedactionList,
          ).catch(() => {});
        },
        onLog: async (severity, msg, kind = "log", metadata = {}) => log("CODING", severity, msg, kind, metadata),
        });
      } else {
        throw primaryError;
      }
    }

    if (providerResult.agentQuestion) {
      await supabaseClient.emitCallback(
        {
          task_id: taskId,
          status: "REVIEW_REQUIRED",
          last_checkpoint_stage: "WAITING_FOR_INPUT",
          antigravity_session_id: providerResult.antigravitySessionId ?? task.antigravity_session_id ?? null,
          agent_question: {
            question: String(providerResult.agentQuestion),
            context: `Task #${task.display_number ?? ""} on ${task.feature_branch}`,
          },
          logs: [{ stage: "CODING", severity: "INFO", message: `Agent asked: ${providerResult.agentQuestion}` }],
        },
        secretRedactionList,
      );
      return { status: "WAITING_FOR_INPUT", question: providerResult.agentQuestion };
    }

    if (await abortIfCancelled()) return { status: "CANCELLED" };

    // 6. Inspect & apply any returned edits safely (SDK agents may also edit workspaceDir directly)
    const applied = Array.isArray(providerResult.edits) && providerResult.edits.length > 0
      ? await applyEditsSafely(workspaceDir, providerResult.edits)
      : [];
    const summariesByPath = Object.fromEntries(applied.map((a) => [a.path, a.summary]));
    const collectLocalOnly = isDirectLocalWorkspace && !hasRemoteRepo;
    const diffBase = prep.mergeBaseSha ?? prep.baseSha;
    let changedFiles = collectLocalOnly
      ? await collectLocalWorkspaceChanges(workspaceDir, summariesByPath)
      : await workspaceOps.collectWorkingTreeChanges(workspaceDir, diffBase, summariesByPath);

    // 7 & 8. Install dependencies + run lint, build, and automated tests (with 1 auto-repair pass on failure)
    await supabaseClient.emitCallback(
      {
        task_id: taskId,
        status: "TESTING",
        progress: 0.62,
        changed_files: changedFiles,
        usage_record: providerResult.usageRecord,
        logs: [{ stage: "TESTING", severity: "STEP", message: `Detected ${frameworkInfo.framework}. Running verification checks.` }],
      },
      secretRedactionList,
    );

    let testSummary = await verifyFn(workspaceDir, frameworkInfo, {
      onLog: async (severity, msg) => log("TESTING", severity, msg),
      secrets: secretRedactionList,
    });

    if ((!testSummary.build_passed || testSummary.failed_count > 0) && !(await supabaseClient.isCancellationRequested(taskId))) {
      await log("TESTING", "WARN", "Verification failed; requesting automatic repair pass from active provider.");
      const repairMessages = [
        ...messages,
        {
          sender: "system",
          author_label: "Verification Runner",
          body: `Build/test failed with output:\n${testSummary.failureOutput ?? "Unknown error"}\nFix the failing files and keep existing architecture intact.`,
        },
      ];
      const repairResult = await provider.execute({
        taskId,
        sessionDir,
        workspaceDir,
        model: activeModel,
        instructionsText,
        messages: repairMessages,
        repoFiles: await listRepoFiles(workspaceDir),
        frameworkInfo,
        antigravityAuth: antigravityCredentials,
        isolatedHome,
        onFileActivity: async (fa) => {
          await supabaseClient.emitCallback(
            {
              task_id: taskId,
              file_activity: {
                workspace_path: workspaceDir,
                file_path: fa.file_path,
                action: fa.action,
                source: fa.source || "acp",
                at: fa.at,
              },
            },
            secretRedactionList,
          ).catch(() => {});
        },
        onLog: async (severity, msg, kind = "log", metadata = {}) => log("CODING", severity, msg, kind, metadata),
      });
      if (Array.isArray(repairResult.edits) && repairResult.edits.length > 0) {
        await applyEditsSafely(workspaceDir, repairResult.edits);
      }
      changedFiles = collectLocalOnly
        ? await collectLocalWorkspaceChanges(workspaceDir, summariesByPath)
        : await workspaceOps.collectWorkingTreeChanges(workspaceDir, diffBase, summariesByPath);
      testSummary = await verifyFn(workspaceDir, frameworkInfo, {
        onLog: async (severity, msg) => log("TESTING", severity, msg),
        secrets: secretRedactionList,
      });
    }

    // 10a. Commit changes locally on feature branch (skip blind auto-commit on existing user local workspaces so uncommitted work is never overwritten)
    const commitRes = collectLocalOnly
      ? { committed: false, commitSha: null }
      : await workspaceOps.commitWorkingTree(
          workspaceDir,
          `agenthub: ${task.title} (rev ${task.revision_count ?? 1})`,
        );
    const shouldPushFeatureBranch =
      Boolean(cloneUrl && accessToken && commitRes.committed) &&
      (task.authorize_push === true || task.execution_target !== "container_worker");
    if (shouldPushFeatureBranch) {
      await workspaceOps.pushFeatureBranch({
        workspaceDir,
        cloneUrl,
        featureBranch: task.feature_branch,
        baseBranch: task.base_branch,
        accessToken,
      });
    } else if (commitRes.committed && task.authorize_push === false && task.execution_target === "container_worker") {
      await log("CODING", "INFO", `Committed changes locally on ${task.feature_branch}; waiting for explicit user push authorization.`);
    }

    // 9 & 10b. Publish preview (or report build failure cleanly)
    await supabaseClient.emitCallback(
      {
        task_id: taskId,
        status: "BUILDING_PREVIEW",
        progress: 0.72,
        commit_sha: commitRes.commitSha,
        test_summary: testSummary,
        logs: [{ stage: "BUILDING_PREVIEW", severity: "STEP", message: "Publishing preview deployment..." }],
      },
      secretRedactionList,
    );

    const preview = collectLocalOnly && !process.env.VERCEL_TOKEN && !process.env.AGENTHUB_VERCEL_TOKEN
      ? {
          status: "NOT_APPLICABLE",
          url: null,
          deployment_id: null,
          provider: "local",
          framework: frameworkInfo.framework,
          build_command: frameworkInfo.buildCommand ?? "",
          start_command: frameworkInfo.startCommand ?? "",
          build_log_excerpt: [],
          build_error_message: frameworkInfo.framework === "Swift / iOS"
            ? "Native iOS target builds in Xcode on Mac."
            : "Local Windows workspace updated. Configure VERCEL_TOKEN for shareable web previews.",
        }
      : await previewFn({
          workspaceDir,
          task,
          frameworkInfo,
          buildPassed: testSummary.build_passed,
          failureOutput: testSummary.failureOutput,
        });

    if (preview.status === "FAILED" || !testSummary.build_passed) {
      await supabaseClient.emitCallback(
        {
          task_id: taskId,
          status: "FAILED",
          progress: 0.72,
          preview,
          error_message: preview.build_error_message ?? "Automated build or test check failed.",
          logs: [{ stage: "FAILED", severity: "ERR", message: preview.build_error_message ?? "Build failed." }],
        },
        secretRedactionList,
      );
      return { status: "FAILED", preview, testSummary };
    }

    const updatedDecisions = Array.isArray(projectMemory?.recent_decisions)
      ? [...projectMemory.recent_decisions.slice(-4), `${task.title}: ${providerResult.summary ?? "Completed"}`]
      : [`${task.title}: ${providerResult.summary ?? "Completed"}`];

    await supabaseClient.emitCallback(
      {
        task_id: taskId,
        status: "REVIEW_REQUIRED",
        progress: 0.80,
        last_checkpoint_stage: "REVIEW_REQUIRED",
        provider_kind: activeProviderKind,
        fallback_from_provider: fallbackFromProvider,
        plan_summary: providerResult.planSummary ?? null,
        agent_explanation: providerResult.agentExplanation ?? providerResult.summary ?? null,
        antigravity_session_id: providerResult.antigravitySessionId ?? null,
        acp_cwd: providerResult.acpCwd ?? workspaceDir ?? null,
        antigravity_tier: providerResult.antigravityTier ?? null,
        last_usage_snapshot: providerResult.lastUsageSnapshot ?? null,
        changed_files: changedFiles,
        preview,
        cloud_workspace_update: {
          window_id: resolvedActiveWindowId,
          workspace_path: workspaceDir,
          current_branch: task.feature_branch,
          last_synced_sha: commitRes.commitSha ?? null,
          active_session_ids: [],
          status: "READY",
        },
        project_memory_update: hasRemoteRepo
          ? {
              summary: projectMemory?.summary || `Active ${frameworkInfo.framework} repository (${task.repository_name}).`,
              conventions: projectMemory?.conventions || "",
              recent_decisions: updatedDecisions,
            }
          : undefined,
        logs: [{ stage: "REVIEW_REQUIRED", severity: "PASS", entry_kind: "log", message: "Task ready for user review." }],
      },
      secretRedactionList,
    );

    return {
      status: "REVIEW_REQUIRED",
      providerKind: activeProviderKind,
      fallbackFromProvider,
      commitSha: commitRes.commitSha,
      changedFiles,
      testSummary,
      preview,
    };
  } catch (error) {
    await supabaseClient.emitCallback(
      {
        task_id: taskId,
        status: "FAILED",
        error_message: error.message,
        logs: [{ stage: "FAILED", severity: "ERR", message: error.message }],
      },
      secretRedactionList,
    ).catch(() => {});
    throw error;
  } finally {
    taskControlRegistry?.delete(taskId);
    activeSessionRegistry?.delete(taskId);
    if (workspaceDir && !persistWorkspace) {
      await fs.rm(workspaceDir, { recursive: true, force: true }).catch(() => {});
    }
    if (isolatedHome) {
      await fs.rm(isolatedHome, { recursive: true, force: true }).catch(() => {});
    }
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const taskId = process.env.AGENTHUB_TASK_ID;
  const action = process.env.AGENTHUB_ACTION || "start";
  const prTitle = process.env.AGENTHUB_PR_TITLE || null;
  const prBody = process.env.AGENTHUB_PR_BODY || null;

  executeWorkerTask({ taskId, action, prTitle, prBody })
    .then((res) => {
      console.log(JSON.stringify({ ok: true, status: res.status }));
    })
    .catch((err) => {
      console.error(err);
      process.exit(1);
    });
}
