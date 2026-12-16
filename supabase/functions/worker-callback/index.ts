import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { isValidCloudPreviewUrl, verifyHmacSha256 } from "../_shared/security.ts";
import { sendApnsPushForEvent } from "../_shared/apns.ts";

const REVIEW_PROMPT_MESSAGE = "Your latest version is ready! Review the preview. Would you like any changes?";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return errorResponse("Method not allowed", 405);
  }

  const secret = Deno.env.get("AGENTHUB_WORKER_CALLBACK_SECRET") ?? Deno.env.get("AGENTHUB_TOKEN") ?? "";
  const rawBody = await req.text();
  const signature = req.headers.get("X-AgentHub-Signature");

  const valid = await verifyHmacSha256(secret, rawBody, signature);
  if (!valid) {
    return errorResponse("Invalid worker callback signature", 401);
  }

  let payload: Record<string, unknown>;
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return errorResponse("Invalid JSON", 400);
  }

  // Optional worker heartbeat / registration call
  if (payload.worker_heartbeat && typeof payload.worker_heartbeat === "object") {
    const hb = payload.worker_heartbeat as Record<string, unknown>;
    const supabaseUrlHb = Deno.env.get("SUPABASE_URL") ?? "";
    const supabaseKeyHb = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY") ?? "";
    const sbHb = createClient(supabaseUrlHb, supabaseKeyHb);
    const workerNameHb = String(hb.name ?? "container-worker");
    const { data: upsertedWorker } = await sbHb.from("cloud_workers").upsert(
      {
        name: workerNameHb,
        worker_kind: String(hb.worker_kind ?? "docker_container"),
        status: String(hb.status ?? "online"),
        endpoint_url: hb.endpoint_url ? String(hb.endpoint_url) : null,
        capabilities: typeof hb.capabilities === "object" && hb.capabilities ? hb.capabilities : {},
        last_heartbeat_at: new Date().toISOString(),
      },
      { onConflict: "name" },
    ).select("id").maybeSingle();

    const agyIdentity = typeof hb.antigravity_identity === "string" ? hb.antigravity_identity.trim() : "";
    if (agyIdentity && Array.isArray(hb.workspaces)) {
      const { data: ownerAccounts } = await sbHb
        .from("antigravity_accounts")
        .select("user_id, workspace_profile_id")
        .eq("auth_mode", "agy_cli_session")
        .eq("account_identity", agyIdentity);

      const seenUsers = new Set<string>();
      const liveOpenPaths = new Set(
        (hb.workspaces as Array<Record<string, unknown>>)
          .filter((w) => Boolean(w.is_live_open) && w.workspace_path)
          .map((w) => String(w.workspace_path).trim().toLowerCase()),
      );

      for (const acct of ownerAccounts ?? []) {
        const uid = String(acct.user_id);
        const nowIso = new Date().toISOString();

        for (const ws of hb.workspaces as Array<Record<string, unknown>>) {
          const wsPath = String(ws.workspace_path ?? "").trim();
          if (!wsPath) continue;
          const isLiveOpen = Boolean(ws.is_live_open ?? false);
          const patch: Record<string, unknown> = {
            user_id: acct.user_id,
            workspace_profile_id: acct.workspace_profile_id ?? null,
            worker_id: upsertedWorker?.id ?? null,
            worker_name: workerNameHb,
            name: String(ws.name ?? wsPath.split(/[\\/]/).pop() ?? "Workspace"),
            project_kind: String(ws.project_kind ?? "local"),
            workspace_path: wsPath,
            current_branch: String(ws.current_branch ?? "main"),
            git_remote_url: ws.git_remote_url ? String(ws.git_remote_url) : null,
            framework: ws.framework ? String(ws.framework) : null,
            is_dirty: Boolean(ws.is_dirty ?? false),
            changed_files_summary: Array.isArray(ws.changed_files_summary) ? ws.changed_files_summary.slice(0, 30) : [],
            recent_file_events: Array.isArray(ws.recent_file_events) ? ws.recent_file_events.slice(0, 25) : [],
            recently_modified_file: ws.recently_modified_file ? String(ws.recently_modified_file) : null,
            recently_modified_at: ws.recently_modified_at ? String(ws.recently_modified_at) : null,
            active_editor_file: ws.active_editor_file ? String(ws.active_editor_file) : null,
            preview_url: ws.preview_url ? String(ws.preview_url) : null,
            is_live_open: isLiveOpen,
            is_focused_window: Boolean(ws.is_focused_window ?? false),
            live_source: ws.live_source ? String(ws.live_source) : null,
            window_id: ws.window_id ? String(ws.window_id) : null,
            process_id: typeof ws.process_id === "number" ? ws.process_id : null,
            os_window_handle: ws.os_window_handle ? String(ws.os_window_handle) : null,
            active_session_ids: Array.isArray(ws.active_session_ids) ? ws.active_session_ids.slice(0, 20) : [],
            status: String(ws.status ?? (isLiveOpen ? "RUNNING" : "READY")),
            last_active_at: ws.last_active_at ? String(ws.last_active_at) : nowIso,
          };
          if (isLiveOpen) {
            patch.closed_at = null;
          }
          if (ws.last_agent_file) {
            patch.last_agent_file = String(ws.last_agent_file);
            patch.last_agent_action = ws.last_agent_action ? String(ws.last_agent_action) : "modified";
            patch.last_agent_at = ws.last_agent_at ? String(ws.last_agent_at) : nowIso;
          }
          await sbHb.from("cloud_workspaces").upsert(patch, { onConflict: "user_id,workspace_path" });
        }

        if (hb.reconcile_live_windows === true && !seenUsers.has(uid)) {
          seenUsers.add(uid);
          const { data: currentlyLive } = await sbHb
            .from("cloud_workspaces")
            .select("id, workspace_path")
            .eq("user_id", uid)
            .eq("is_live_open", true);
          for (const row of currentlyLive ?? []) {
            if (!liveOpenPaths.has(String(row.workspace_path ?? "").trim().toLowerCase())) {
              await sbHb
                .from("cloud_workspaces")
                .update({
                  is_live_open: false,
                  is_focused_window: false,
                  live_source: null,
                  active_session_ids: [],
                  closed_at: nowIso,
                  status: "IDLE",
                })
                .eq("id", row.id);
            }
          }
        }
      }
    }
    if (!payload.task_id) {
      return jsonResponse({ ok: true, heartbeat: true });
    }
  }

  const taskId = String(payload.task_id ?? "");
  if (!taskId) {
    return errorResponse("task_id is required", 400);
  }

  // Worker callback is verified via HMAC-SHA256 above and runs server-side with service_role.
  const supabase = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY") ?? "",
  );

  const { data: task, error: taskFetchError } = await supabase
    .from("tasks")
    .select("*")
    .eq("id", taskId)
    .single();

  if (taskFetchError || !task) {
    return errorResponse("Task not found", 404);
  }

  const updates: Record<string, unknown> = {};
  if (payload.status) updates.status = payload.status;
  if (typeof payload.progress === "number") updates.progress = payload.progress;
  if (payload.provider_kind) updates.provider_kind = payload.provider_kind;
  if (payload.fallback_from_provider) updates.fallback_from_provider = payload.fallback_from_provider;
  if (payload.commit_sha) updates.commit_sha = payload.commit_sha;
  if (payload.rollback_commit_sha) updates.rollback_commit_sha = payload.rollback_commit_sha;
  if (payload.last_checkpoint_stage) updates.last_checkpoint_stage = payload.last_checkpoint_stage;
  if (typeof payload.pull_request_number === "number") updates.pull_request_number = payload.pull_request_number;
  if (payload.pull_request_url) updates.pull_request_url = payload.pull_request_url;
  if (payload.plan_summary !== undefined) updates.plan_summary = payload.plan_summary;
  if (payload.agent_explanation !== undefined) updates.agent_explanation = payload.agent_explanation;
  if (payload.antigravity_session_id) updates.antigravity_session_id = payload.antigravity_session_id;
  if (payload.window_id) updates.window_id = payload.window_id;
  if (payload.acp_cwd) updates.acp_cwd = payload.acp_cwd;
  if (payload.antigravity_tier) updates.antigravity_tier = payload.antigravity_tier;
  if (payload.last_usage_snapshot !== undefined) updates.last_usage_snapshot = payload.last_usage_snapshot;
  if (typeof payload.is_paused === "boolean") updates.is_paused = payload.is_paused;
  if (payload.error_message !== undefined) updates.error_message = payload.error_message;

  if (Object.keys(updates).length > 0) {
    const { error: updateErr } = await supabase
      .from("tasks")
      .update(updates)
      .eq("id", taskId);
    if (updateErr) return errorResponse(updateErr.message, 400);
  }

  if (payload.auth_expired === true && task.antigravity_account_id) {
    await supabase
      .from("antigravity_accounts")
      .update({
        auth_status: "expired",
        last_error: String(payload.error_message ?? "Antigravity authentication expired or was rejected."),
      })
      .eq("id", task.antigravity_account_id);
  }

  if (payload.usage_record && typeof payload.usage_record === "object") {
    const usage = payload.usage_record as Record<string, unknown>;
    await supabase.from("ai_usage_records").insert({
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      antigravity_account_id: task.antigravity_account_id ?? null,
      task_id: taskId,
      provider_kind: String(usage.provider_kind ?? payload.provider_kind ?? task.provider_kind),
      model: String(usage.model ?? task.selected_model),
      tokens_used: typeof usage.tokens_used === "number" ? usage.tokens_used : null,
      requests_count: typeof usage.requests_count === "number" ? usage.requests_count : 1,
      estimated_cost_usd: typeof usage.estimated_cost_usd === "number" ? usage.estimated_cost_usd : null,
      telemetry_available: Boolean(usage.telemetry_available ?? false),
      notes: usage.notes ? String(usage.notes) : null,
    });
  }

  if (payload.fallback_notice) {
    await supabase.from("task_messages").insert({
      task_id: taskId,
      user_id: task.user_id,
      sender: "system",
      author_label: "Provider Fallback",
      body: String(payload.fallback_notice),
      revision_tag: Number(task.revision_count ?? 1),
    });
  }

  if (Array.isArray(payload.logs) && payload.logs.length > 0) {
    const validKinds = new Set(["log", "plan", "terminal", "tool", "thought"]);
    const logRows = payload.logs.map((entry: Record<string, unknown>) => {
      const rawKind = String(entry.entry_kind ?? "log").toLowerCase();
      return {
        task_id: taskId,
        user_id: task.user_id,
        stage: String(entry.stage ?? payload.status ?? task.status),
        severity: String(entry.severity ?? "INFO"),
        entry_kind: validKinds.has(rawKind) ? rawKind : "log",
        metadata: typeof entry.metadata === "object" && entry.metadata ? entry.metadata : {},
        message: String(entry.message ?? ""),
      };
    });
    await supabase.from("task_logs").insert(logRows);
  }

  if (payload.cloud_workspace_update && typeof payload.cloud_workspace_update === "object") {
    const cw = payload.cloud_workspace_update as Record<string, unknown>;
    const wsPath = String(cw.workspace_path ?? task.local_workspace_path ?? `/workspaces/${task.repository_name}`);
    const conflictCols = task.repository_id ? "user_id,repository_id" : "user_id,workspace_path";
    const upsertBody: Record<string, unknown> = {
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      repository_id: task.repository_id ?? null,
      name: String(cw.name ?? task.repository_name),
      workspace_path: wsPath,
      current_branch: String(cw.current_branch ?? task.feature_branch),
      last_synced_sha: cw.last_synced_sha ? String(cw.last_synced_sha) : (payload.commit_sha ? String(payload.commit_sha) : null),
      status: String(cw.status ?? "READY"),
      last_active_at: new Date().toISOString(),
    };
    if (cw.last_agent_file) upsertBody.last_agent_file = String(cw.last_agent_file);
    if (cw.last_agent_action) upsertBody.last_agent_action = String(cw.last_agent_action);
    if (cw.last_agent_at) upsertBody.last_agent_at = String(cw.last_agent_at);
    if (cw.recently_modified_file) upsertBody.recently_modified_file = String(cw.recently_modified_file);
    if (cw.recently_modified_at) upsertBody.recently_modified_at = String(cw.recently_modified_at);
    if (cw.window_id) upsertBody.window_id = String(cw.window_id);
    if (Array.isArray(cw.active_session_ids)) upsertBody.active_session_ids = cw.active_session_ids.slice(0, 20);
    if (Array.isArray(cw.recent_file_events)) upsertBody.recent_file_events = cw.recent_file_events.slice(0, 25);
    if (Array.isArray(cw.changed_files_summary)) upsertBody.changed_files_summary = cw.changed_files_summary.slice(0, 30);
    if (typeof cw.is_dirty === "boolean") upsertBody.is_dirty = cw.is_dirty;

    await supabase
      .from("cloud_workspaces")
      .upsert(upsertBody, { onConflict: conflictCols });
  }

  if (payload.file_activity && typeof payload.file_activity === "object") {
    const fa = payload.file_activity as Record<string, unknown>;
    const targetPath = String(fa.workspace_path ?? task.local_workspace_path ?? "");
    const filePath = String(fa.file_path ?? "");
    if (targetPath && filePath) {
      const action = String(fa.action ?? "modified");
      const atIso = String(fa.at ?? new Date().toISOString());
      const { data: existingWs } = await supabase
        .from("cloud_workspaces")
        .select("id, recent_file_events")
        .eq("user_id", task.user_id)
        .eq("workspace_path", targetPath)
        .maybeSingle();
      const prevEvents = Array.isArray(existingWs?.recent_file_events) ? existingWs.recent_file_events : [];
      const nextEvents = [{ file_path: filePath, action, source: String(fa.source ?? "acp"), at: atIso }, ...prevEvents].slice(0, 25);
      await supabase
        .from("cloud_workspaces")
        .upsert(
          {
            user_id: task.user_id,
            workspace_profile_id: task.workspace_profile_id ?? null,
            repository_id: task.repository_id ?? null,
            name: task.repository_name,
            workspace_path: targetPath,
            last_agent_file: filePath,
            last_agent_action: action,
            last_agent_at: atIso,
            recently_modified_file: action === "read" ? undefined : filePath,
            recently_modified_at: action === "read" ? undefined : atIso,
            recent_file_events: nextEvents,
            status: "RUNNING",
            last_active_at: atIso,
          },
          { onConflict: "user_id,workspace_path" },
        );
    }
  }

  if (Array.isArray(payload.changed_files) && payload.changed_files.length > 0) {
    const revNum = Number(task.revision_count ?? 1);
    await supabase
      .from("task_code_changes")
      .delete()
      .eq("task_id", taskId)
      .eq("revision_number", revNum);

    const changeRows = payload.changed_files.map((file: Record<string, unknown>) => ({
      task_id: taskId,
      user_id: task.user_id,
      revision_number: revNum,
      file_path: String(file.path ?? ""),
      change_kind: String(file.kind ?? "Modified"),
      additions: Number(file.additions ?? 0),
      deletions: Number(file.deletions ?? 0),
      summary: String(file.summary ?? ""),
      diff_lines: file.diff_lines ?? [],
    }));
    await supabase.from("task_code_changes").insert(changeRows);
  }

  if (payload.test_summary && typeof payload.test_summary === "object") {
    const revNum = Number(task.revision_count ?? 1);
    const ts = payload.test_summary as Record<string, unknown>;
    await supabase
      .from("task_test_runs")
      .delete()
      .eq("task_id", taskId)
      .eq("revision_number", revNum);

    await supabase.from("task_test_runs").insert({
      task_id: taskId,
      user_id: task.user_id,
      revision_number: revNum,
      total_count: Number(ts.total_count ?? 0),
      passed_count: Number(ts.passed_count ?? 0),
      failed_count: Number(ts.failed_count ?? 0),
      lint_passed: Boolean(ts.lint_passed ?? true),
      build_passed: Boolean(ts.build_passed ?? true),
      command: String(ts.command ?? "npm test"),
      duration_seconds: Number(ts.duration_seconds ?? 0),
      cases: ts.cases ?? [],
    });
  }

  let previewUrlToAttach: string | null = null;
  if (payload.preview && typeof payload.preview === "object") {
    const revNum = Number(task.revision_count ?? 1);
    const prev = payload.preview as Record<string, unknown>;
    const candidateUrl = (prev.url as string | null | undefined) ?? null;
    if (candidateUrl && !isValidCloudPreviewUrl(candidateUrl)) {
      return errorResponse("Rejected preview URL: only non-localhost HTTPS URLs are allowed.", 422);
    }
    previewUrlToAttach = candidateUrl;

    await supabase
      .from("task_previews")
      .delete()
      .eq("task_id", taskId)
      .eq("revision_number", revNum);

    await supabase.from("task_previews").insert({
      task_id: taskId,
      user_id: task.user_id,
      revision_number: revNum,
      status: String(prev.status ?? "READY"),
      preview_url: candidateUrl,
      deployment_id: (prev.deployment_id as string | null) ?? null,
      provider: String(prev.provider ?? "vercel"),
      framework: String(prev.framework ?? "Next.js"),
      build_command: String(prev.build_command ?? "npm run build"),
      start_command: String(prev.start_command ?? "npm run start"),
      build_log_excerpt: prev.build_log_excerpt ?? [],
      build_error_message: (prev.build_error_message as string | null) ?? null,
    });
  }

  if (payload.project_memory_update && typeof payload.project_memory_update === "object") {
    const mem = payload.project_memory_update as Record<string, unknown>;
    const memRecord: Record<string, unknown> = {
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      repository_id: task.repository_id,
      summary: String(mem.summary ?? ""),
      conventions: String(mem.conventions ?? ""),
      recent_decisions: Array.isArray(mem.recent_decisions) ? mem.recent_decisions : [],
    };
    const conflictCols = task.workspace_profile_id ? "workspace_profile_id,repository_id" : "user_id,repository_id";
    await supabase.from("project_memories").upsert(memRecord, { onConflict: conflictCols });
  }

  if (payload.agent_question && typeof payload.agent_question === "object") {
    const q = payload.agent_question as Record<string, unknown>;
    await supabase.from("agent_questions").insert({
      task_id: taskId,
      user_id: task.user_id,
      question: String(q.question ?? ""),
      context: String(q.context ?? ""),
      status: "PENDING",
    });
    const resolvedWindowId = String(payload.window_id ?? task.window_id ?? "");
    const resolvedWorkspaceId = task.local_workspace_id ? String(task.local_workspace_id) : null;
    await supabase.from("notifications").insert({
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      local_workspace_id: resolvedWorkspaceId,
      window_id: resolvedWindowId || null,
      task_id: taskId,
      category: "AGENT_NEEDS_INPUT",
      title: String(q.question ?? "Agent needs your input"),
      subtitle: `${task.repository_name} · ${task.title}`,
      body: String(q.context ?? "Open SparkFlow to reply."),
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: "Input Needed",
    });
    await sendApnsPushForEvent(supabase, {
      userId: String(task.user_id),
      category: "AGENT_NEEDS_INPUT",
      title: `${task.repository_name} — Agent Needs Input`,
      subtitle: task.title,
      body: "Antigravity asked a question. Tap to reply in context.",
      taskId,
      localWorkspaceId: resolvedWorkspaceId,
      windowId: resolvedWindowId || null,
      acpSessionId: String(payload.antigravity_session_id ?? task.antigravity_session_id ?? "") || null,
      deepLink: `sparkflow://task/${taskId}${resolvedWorkspaceId ? `?workspace_id=${resolvedWorkspaceId}` : ""}`,
    });
  }

  const eventWindowId = String(payload.window_id ?? task.window_id ?? "");
  const eventWorkspaceId = task.local_workspace_id ? String(task.local_workspace_id) : null;
  const eventSessionId = String(payload.antigravity_session_id ?? task.antigravity_session_id ?? "") || null;

  if (payload.status === "REVIEW_REQUIRED" && task.status !== "REVIEW_REQUIRED") {
    await supabase.from("task_messages").insert({
      task_id: taskId,
      user_id: task.user_id,
      sender: "agent",
      author_label: String(payload.provider_kind ?? task.provider_kind),
      body: REVIEW_PROMPT_MESSAGE,
      revision_tag: Number(task.revision_count ?? 1),
      related_preview_url: previewUrlToAttach,
    });
    await supabase.from("notifications").insert({
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      local_workspace_id: eventWorkspaceId,
      window_id: eventWindowId || null,
      task_id: taskId,
      category: "TASK_APPROVAL",
      title: `${task.title} is ready!`,
      subtitle: `${task.repository_name} · Revision #${task.revision_count ?? 1}`,
      body: previewUrlToAttach ? "Preview ready for review." : "Code changes and tests ready for review.",
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: previewUrlToAttach ? "Preview Ready" : "Review",
    });
    await sendApnsPushForEvent(supabase, {
      userId: String(task.user_id),
      category: "TASK_APPROVAL",
      title: `${task.repository_name} — Ready for Review`,
      subtitle: task.title,
      body: previewUrlToAttach ? "Preview deployment and checks completed." : "Changes and verification checks completed.",
      taskId,
      localWorkspaceId: eventWorkspaceId,
      windowId: eventWindowId || null,
      acpSessionId: eventSessionId,
      deepLink: `sparkflow://task/${taskId}${eventWorkspaceId ? `?workspace_id=${eventWorkspaceId}` : ""}`,
    });
  } else if (payload.status === "COMPLETED" && task.status !== "COMPLETED") {
    await supabase.from("notifications").insert({
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      local_workspace_id: eventWorkspaceId,
      window_id: eventWindowId || null,
      task_id: taskId,
      category: "AGENT_COMPLETED",
      title: `${task.title} completed`,
      subtitle: task.repository_name,
      body: "Antigravity finished executing in this workspace.",
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: "Completed",
    });
    await sendApnsPushForEvent(supabase, {
      userId: String(task.user_id),
      category: "AGENT_COMPLETED",
      title: `${task.repository_name} — Task Completed`,
      subtitle: task.title,
      body: "Open SparkFlow to inspect files and results.",
      taskId,
      localWorkspaceId: eventWorkspaceId,
      windowId: eventWindowId || null,
      acpSessionId: eventSessionId,
      deepLink: `sparkflow://task/${taskId}${eventWorkspaceId ? `?workspace_id=${eventWorkspaceId}` : ""}`,
    });
  } else if (payload.status === "PR_CREATED" && payload.pull_request_number && task.status !== "PR_CREATED") {
    await supabase.from("task_messages").insert({
      task_id: taskId,
      user_id: task.user_id,
      sender: "system",
      author_label: "GitHub",
      body: `Pull Request #${payload.pull_request_number} created against ${task.base_branch}. Merging into ${task.base_branch} requires your explicit approval.`,
      revision_tag: Number(task.revision_count ?? 1),
      related_preview_url: previewUrlToAttach,
    });
    await supabase.from("notifications").insert({
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      local_workspace_id: eventWorkspaceId,
      window_id: eventWindowId || null,
      task_id: taskId,
      category: "AGENT_COMPLETED",
      title: `PR #${payload.pull_request_number} opened`,
      subtitle: task.repository_name,
      body: `Branch ${task.feature_branch} pushed. Merge awaits explicit approval.`,
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: `PR #${payload.pull_request_number}`,
    });
    await sendApnsPushForEvent(supabase, {
      userId: String(task.user_id),
      category: "AGENT_COMPLETED",
      title: `${task.repository_name} — PR #${payload.pull_request_number} Opened`,
      subtitle: task.title,
      body: `Feature branch pushed. Merge awaits explicit approval.`,
      taskId,
      localWorkspaceId: eventWorkspaceId,
      windowId: eventWindowId || null,
      acpSessionId: eventSessionId,
      deepLink: `sparkflow://task/${taskId}${eventWorkspaceId ? `?workspace_id=${eventWorkspaceId}` : ""}`,
    });
  } else if (payload.status === "FAILED" && task.status !== "FAILED") {
    await supabase.from("notifications").insert({
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      local_workspace_id: eventWorkspaceId,
      window_id: eventWindowId || null,
      task_id: taskId,
      category: "AGENT_FAILED",
      title: `${task.title} failed`,
      subtitle: task.repository_name,
      body: String(payload.error_message ?? "Cloud worker execution failed."),
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: "Failed",
    });
    await sendApnsPushForEvent(supabase, {
      userId: String(task.user_id),
      category: "AGENT_FAILED",
      title: `${task.repository_name} — Task Failed`,
      subtitle: task.title,
      body: "An execution error occurred. Open SparkFlow to inspect logs.",
      taskId,
      localWorkspaceId: eventWorkspaceId,
      windowId: eventWindowId || null,
      acpSessionId: eventSessionId,
      deepLink: `sparkflow://task/${taskId}${eventWorkspaceId ? `?workspace_id=${eventWorkspaceId}` : ""}`,
    });
  }

  let createdPermissionId: string | null = null;
  let apnsResult = null;
  if (payload.permission_request && typeof payload.permission_request === "object") {
    const pr = payload.permission_request as Record<string, unknown>;
    const permWindowId = pr.window_id ? String(pr.window_id) : (eventWindowId || null);
    const permWorkspaceId = pr.local_workspace_id ? String(pr.local_workspace_id) : eventWorkspaceId;
    const permWorkspacePath = pr.workspace_path ? String(pr.workspace_path) : (task.local_workspace_path ?? null);
    const permProjectName = pr.project_name ? String(pr.project_name) : task.repository_name;
    const permSessionId = pr.acp_session_id ? String(pr.acp_session_id) : eventSessionId;

    // Expire any older un-decided PENDING rows on this task (for example from a restarted ACP process)
    // so the user never sees ghost duplicate approval cards blocking the live permission request.
    await supabase
      .from("permission_requests")
      .update({
        status: "EXPIRED",
        decision_note: "Superseded by a newer Antigravity ACP permission request.",
        decided_at: new Date().toISOString(),
      })
      .eq("task_id", taskId)
      .eq("status", "PENDING");

    const { data: insertedPerm, error: permInsErr } = await supabase
      .from("permission_requests")
      .insert({
        user_id: task.user_id,
        workspace_profile_id: task.workspace_profile_id ?? null,
        local_workspace_id: permWorkspaceId,
        window_id: permWindowId,
        workspace_path: permWorkspacePath,
        project_name: permProjectName,
        acp_session_id: permSessionId,
        task_id: taskId,
        tool_call_id: String(pr.tool_call_id ?? ""),
        rpc_request_id: String(pr.rpc_request_id ?? ""),
        tool_name: String(pr.tool_name ?? "tool"),
        action_title: String(pr.action_title ?? "Approve action"),
        command_line: pr.command_line ? String(pr.command_line) : null,
        arguments: typeof pr.arguments === "object" && pr.arguments ? pr.arguments : {},
        affected_files: Array.isArray(pr.affected_files) ? pr.affected_files.map(String) : [],
        risk_level: String(pr.risk_level ?? "medium"),
        options: Array.isArray(pr.options) ? pr.options : [],
        status: "PENDING",
      })
      .select("id")
      .single();
    if (permInsErr) return errorResponse(permInsErr.message, 400);
    createdPermissionId = String(insertedPerm.id);

    await supabase
      .from("tasks")
      .update({ status: "WAITING_PERMISSION" })
      .eq("id", taskId);

    await supabase.from("notifications").insert({
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      local_workspace_id: permWorkspaceId,
      window_id: permWindowId,
      permission_request_id: createdPermissionId,
      task_id: taskId,
      category: "TASK_APPROVAL",
      title: `Permission required: ${String(pr.tool_name ?? "Antigravity Action")}`,
      subtitle: `${permProjectName} · ${task.title}`,
      body: String(pr.command_line ?? pr.action_title ?? "Tap Accept or Reject in SparkFlow."),
      project_name: permProjectName,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: "Permission",
    });

    // Never expose raw command arguments in remote APNs alert text; route directly via deep link.
    const deepParams = new URLSearchParams({ task_id: taskId });
    if (permWorkspaceId) deepParams.set("workspace_id", permWorkspaceId);
    if (permWindowId) deepParams.set("window_id", permWindowId);
    apnsResult = await sendApnsPushForEvent(supabase, {
      userId: String(task.user_id),
      category: "TASK_APPROVAL",
      title: `${permProjectName} — Approval Required`,
      subtitle: String(pr.tool_name ?? "Antigravity Action"),
      body: `${String(pr.risk_level ?? "medium").toUpperCase()} risk action awaiting your decision.`,
      taskId,
      localWorkspaceId: permWorkspaceId,
      windowId: permWindowId,
      permissionRequestId: createdPermissionId,
      acpSessionId: permSessionId,
      deepLink: `sparkflow://approval/${createdPermissionId}?${deepParams.toString()}`,
    });
  }

  if (payload.prompt_queue_update && typeof payload.prompt_queue_update === "object") {
    const pq = payload.prompt_queue_update as Record<string, unknown>;
    if (pq.id) {
      const pqPatch: Record<string, unknown> = {};
      if (pq.status) pqPatch.status = String(pq.status);
      if (pq.error_message !== undefined) pqPatch.error_message = pq.error_message;
      if (pq.started_at) pqPatch.started_at = String(pq.started_at);
      if (pq.completed_at) pqPatch.completed_at = String(pq.completed_at);
      await supabase.from("prompt_queue").update(pqPatch).eq("id", String(pq.id)).eq("task_id", taskId);
    }
  }

  return jsonResponse({
    ok: true,
    task_id: taskId,
    permission_request_id: createdPermissionId,
    apns: apnsResult,
  });
});
