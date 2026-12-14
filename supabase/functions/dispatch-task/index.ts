import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";

type DispatchAction = "start" | "revise" | "push" | "create_pr" | "cancel" | "retry" | "rollback" | "answer_question";

interface DispatchPayload {
  task_id: string;
  action: DispatchAction;
  feedback?: string;
  question_id?: string;
  pr_title?: string;
  pr_body?: string;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return errorResponse("Method not allowed", 405);
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    return errorResponse("Missing Authorization header", 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const supabaseKey = Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY") ?? "";

  // Forward the user's JWT so all queries run strictly under RLS.
  const supabase = createClient(supabaseUrl, supabaseKey, {
    global: { headers: { Authorization: authHeader } },
  });

  const { data: userData, error: authError } = await supabase.auth.getUser();
  if (authError || !userData.user) {
    return errorResponse("Unauthorized", 401);
  }

  let body: DispatchPayload;
  try {
    body = await req.json();
  } catch {
    return errorResponse("Invalid JSON body", 400);
  }

  if (!body.task_id || !body.action) {
    return errorResponse("task_id and action are required", 400);
  }

  const { data: task, error: taskError } = await supabase
    .from("tasks")
    .select("*")
    .eq("id", body.task_id)
    .single();

  if (taskError || !task) {
    return errorResponse("Task not found or access denied", 404);
  }

  if (body.action === "start") {
    if (String(task.status) !== "QUEUED") {
      return errorResponse(`Duplicate start rejected: task is already in ${task.status} state.`, 409);
    }
  }

  if (body.action === "cancel") {
    const { data: updated, error: cancelError } = await supabase
      .from("tasks")
      .update({
        cancel_requested: true,
        status: "CANCELLED",
      })
      .eq("id", task.id)
      .select()
      .single();

    if (cancelError) {
      return errorResponse(cancelError.message, 400);
    }
    return jsonResponse({ task: updated, dispatched: false, action: "cancel" });
  }

  if (body.action === "revise") {
    if (!["REVIEW_REQUIRED", "FAILED"].includes(String(task.status))) {
      return errorResponse(`Cannot request revision while task is in ${task.status} state.`, 409);
    }
    const feedback = (body.feedback ?? "").trim();
    if (!feedback) {
      return errorResponse("feedback is required for revise action", 400);
    }
    const nextRevision = Number(task.revision_count ?? 1) + 1;

    const { error: msgError } = await supabase.from("task_messages").insert({
      task_id: task.id,
      user_id: userData.user.id,
      sender: "user",
      author_label: "You",
      body: feedback,
      revision_tag: nextRevision,
    });
    if (msgError) return errorResponse(msgError.message, 400);

    const { error: updateErr } = await supabase
      .from("tasks")
      .update({
        status: "REVISION_REQUESTED",
        revision_count: nextRevision,
        progress: 0.25,
      })
      .eq("id", task.id);
    if (updateErr) return errorResponse(updateErr.message, 400);
  }

  if (body.action === "push") {
    if (String(task.status) !== "APPROVED") {
      return errorResponse("Task must be APPROVED before pushing to the feature branch.", 409);
    }
    const { error: updateErr } = await supabase
      .from("tasks")
      .update({ status: "PUSHING", progress: 0.90 })
      .eq("id", task.id);
    if (updateErr) return errorResponse(updateErr.message, 400);
  }

  if (body.action === "create_pr") {
    if (!["PUSHING", "APPROVED"].includes(String(task.status))) {
      return errorResponse("Task must be pushed or approved before opening a Pull Request.", 409);
    }
  }

  if (body.action === "retry") {
    if (!["FAILED", "CANCELLED"].includes(String(task.status))) {
      return errorResponse(`Retry is only allowed for FAILED or CANCELLED tasks (current: ${task.status}).`, 409);
    }
    const nextRetry = Number(task.retry_count ?? 0) + 1;
    const { error: retryErr } = await supabase
      .from("tasks")
      .update({
        status: "QUEUED",
        cancel_requested: false,
        error_message: null,
        retry_count: nextRetry,
        progress: 0.08,
      })
      .eq("id", task.id);
    if (retryErr) return errorResponse(retryErr.message, 400);
  }

  if (body.action === "rollback") {
    if (!["REVIEW_REQUIRED", "APPROVED", "PUSHING", "PR_CREATED", "FAILED"].includes(String(task.status))) {
      return errorResponse(`Cannot rollback task while in ${task.status} state.`, 409);
    }
    if (task.feature_branch === task.base_branch || ["main", "master"].includes(String(task.feature_branch))) {
      return errorResponse("Protected base branch cannot be rolled back automatically.", 403);
    }
    await supabase.from("task_messages").insert({
      task_id: task.id,
      user_id: userData.user.id,
      sender: "system",
      author_label: "Rollback",
      body: `Requested safe rollback of feature branch ${task.feature_branch}.`,
      revision_tag: Number(task.revision_count ?? 1),
    });
  }

  if (body.action === "answer_question") {
    const reply = (body.feedback ?? "").trim();
    if (!reply) return errorResponse("Answer text is required.", 400);
    if (body.question_id) {
      await supabase
        .from("agent_questions")
        .update({
          user_reply: reply,
          status: "ANSWERED",
          answered_at: new Date().toISOString(),
        })
        .eq("id", body.question_id);
    }
    await supabase.from("task_messages").insert({
      task_id: task.id,
      user_id: userData.user.id,
      sender: "user",
      author_label: "You",
      body: reply,
      revision_tag: Number(task.revision_count ?? 1),
    });
    await supabase
      .from("tasks")
      .update({ status: "REVISION_REQUESTED", progress: 0.35 })
      .eq("id", task.id);
  }

  // Dispatch external GitHub Actions Cloud Worker (Phase 3 executes inside the runner, never here).
  const workerRepo = Deno.env.get("AGENTHUB_WORKER_REPO"); // e.g. "Lijith-Talluru/agenthub"
  const workerWorkflow = Deno.env.get("AGENTHUB_WORKER_WORKFLOW") ?? "agenthub-worker.yml";
  const workerRef = Deno.env.get("AGENTHUB_WORKER_REF") ?? "main";
  const dispatchToken =
    Deno.env.get("GITHUB_WORKER_DISPATCH_TOKEN") ??
    Deno.env.get("GITHUB_REPO_TOKEN") ??
    Deno.env.get("AGENTHUB_TOKEN");

  if (!workerRepo || !dispatchToken) {
    return jsonResponse({
      dispatched: false,
      queued: true,
      task_id: task.id,
      note: "Task state persisted in Supabase. Configure AGENTHUB_WORKER_REPO and GITHUB_WORKER_DISPATCH_TOKEN to trigger external cloud runner.",
    }, 202);
  }

  const ghResp = await fetch(
    `https://api.github.com/repos/${workerRepo}/actions/workflows/${workerWorkflow}/dispatches`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${dispatchToken}`,
        Accept: "application/vnd.github+json",
        "Content-Type": "application/json",
        "User-Agent": "AgentHub-Dispatch",
      },
      body: JSON.stringify({
        ref: workerRef,
        inputs: {
          task_id: task.id,
          action: body.action,
          pr_title: body.pr_title ?? task.title,
          pr_body: body.pr_body ?? "",
        },
      }),
    },
  );

  if (!ghResp.ok) {
    const detail = await ghResp.text();
    return errorResponse(`Cloud worker dispatch failed (${ghResp.status}): ${detail}`, 502);
  }

  return jsonResponse({
    dispatched: true,
    task_id: task.id,
    action: body.action,
  }, 202);
});
