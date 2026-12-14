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
  if (typeof payload.pull_request_number === "number") updates.pull_request_number = payload.pull_request_number;
  if (payload.pull_request_url) updates.pull_request_url = payload.pull_request_url;
  if (payload.error_message !== undefined) updates.error_message = payload.error_message;

  if (Object.keys(updates).length > 0) {
    const { error: updateErr } = await supabase
      .from("tasks")
      .update(updates)
      .eq("id", taskId);
    if (updateErr) return errorResponse(updateErr.message, 400);
  }

  if (payload.usage_record && typeof payload.usage_record === "object") {
    const usage = payload.usage_record as Record<string, unknown>;
    await supabase.from("ai_usage_records").insert({
      user_id: task.user_id,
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
    const logRows = payload.logs.map((entry: Record<string, unknown>) => ({
      task_id: taskId,
      user_id: task.user_id,
      stage: String(entry.stage ?? payload.status ?? task.status),
      severity: String(entry.severity ?? "INFO"),
      message: String(entry.message ?? ""),
    }));
    await supabase.from("task_logs").insert(logRows);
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
  }

  return jsonResponse({ ok: true, task_id: taskId });
});
