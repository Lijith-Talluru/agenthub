import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { isValidCloudPreviewUrl, verifyHmacSha256 } from "../_shared/security.ts";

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
    await sbHb.from("cloud_workers").upsert(
      {
        name: String(hb.name ?? "container-worker"),
        worker_kind: String(hb.worker_kind ?? "docker_container"),
        status: String(hb.status ?? "online"),
        endpoint_url: hb.endpoint_url ? String(hb.endpoint_url) : null,
        capabilities: typeof hb.capabilities === "object" && hb.capabilities ? hb.capabilities : {},
        last_heartbeat_at: new Date().toISOString(),
      },
      { onConflict: "name" },
    );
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
    await supabase
      .from("cloud_workspaces")
      .upsert(
        {
          user_id: task.user_id,
          workspace_profile_id: task.workspace_profile_id ?? null,
          repository_id: task.repository_id,
          workspace_path: String(cw.workspace_path ?? `/workspaces/${task.repository_name}`),
          current_branch: String(cw.current_branch ?? task.feature_branch),
          last_synced_sha: cw.last_synced_sha ? String(cw.last_synced_sha) : (payload.commit_sha ? String(payload.commit_sha) : null),
          status: String(cw.status ?? "READY"),
          last_active_at: new Date().toISOString(),
        },
        { onConflict: "user_id,repository_id" },
      );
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
    await supabase.from("notifications").insert({
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      task_id: taskId,
      category: "AGENT_NEEDS_INPUT",
      title: String(q.question ?? "Agent needs your input"),
      subtitle: `${task.repository_name} · ${task.title}`,
      body: String(q.context ?? "Open AgentHub to reply."),
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: "Input Needed",
    });
  }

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
      task_id: taskId,
      category: "TASK_APPROVAL",
      title: `${task.title} is ready!`,
      subtitle: `${task.repository_name} · Revision #${task.revision_count ?? 1}`,
      body: previewUrlToAttach ? "Preview ready for review." : "Code changes and tests ready for review.",
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: previewUrlToAttach ? "Preview Ready" : "Review",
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
      task_id: taskId,
      category: "AGENT_COMPLETED",
      title: `PR #${payload.pull_request_number} opened`,
      subtitle: task.repository_name,
      body: `Branch ${task.feature_branch} pushed. Merge awaits explicit approval.`,
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: `PR #${payload.pull_request_number}`,
    });
  } else if (payload.status === "FAILED" && task.status !== "FAILED") {
    await supabase.from("notifications").insert({
      user_id: task.user_id,
      workspace_profile_id: task.workspace_profile_id ?? null,
      task_id: taskId,
      category: "AGENT_FAILED",
      title: `${task.title} failed`,
      subtitle: task.repository_name,
      body: String(payload.error_message ?? "Cloud worker execution failed."),
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: "Failed",
    });
  }

  let createdPermissionId: string | null = null;
  if (payload.permission_request && typeof payload.permission_request === "object") {
    const pr = payload.permission_request as Record<string, unknown>;
    const { data: insertedPerm, error: permInsErr } = await supabase
      .from("permission_requests")
      .insert({
        user_id: task.user_id,
        workspace_profile_id: task.workspace_profile_id ?? null,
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
      task_id: taskId,
      category: "TASK_APPROVAL",
      title: `Permission required: ${String(pr.tool_name ?? "Antigravity Action")}`,
      subtitle: `${task.repository_name} · ${task.title}`,
      body: String(pr.command_line ?? pr.action_title ?? "Tap Accept or Reject in SparkFlow."),
      project_name: task.repository_name,
      provider_kind: String(payload.provider_kind ?? task.provider_kind),
      metadata_badge: "Permission",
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

  return jsonResponse({ ok: true, task_id: taskId, permission_request_id: createdPermissionId });
});
