import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";

interface ManagePromptPayload {
  action: "enqueue" | "update" | "cancel" | "pause" | "resume";
  task_id?: string;
  local_workspace_id?: string;
  window_id?: string;
  acp_session_id?: string;
  prompt_id?: string;
  prompt_text?: string;
}

async function signHmac(secret: string, body: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(body));
  const hex = Array.from(new Uint8Array(sig)).map((b) => b.toString(16).padStart(2, "0")).join("");
  return `sha256=${hex}`;
}

async function notifyPersistentWorker(
  supabaseAdmin: ReturnType<typeof createClient>,
  workerId: string | null | undefined,
  path: string,
  payload: Record<string, unknown>,
): Promise<boolean> {
  let targetUrl: string | null = null;
  if (workerId) {
    const { data: w } = await supabaseAdmin
      .from("cloud_workers")
      .select("endpoint_url, status")
      .eq("id", workerId)
      .maybeSingle();
    if (w?.endpoint_url && ["online", "busy"].includes(String(w.status))) targetUrl = String(w.endpoint_url);
  }
  if (!targetUrl) {
    const { data: w } = await supabaseAdmin
      .from("cloud_workers")
      .select("endpoint_url")
      .in("worker_kind", ["docker_container", "persistent_vm"])
      .in("status", ["online", "busy"])
      .not("endpoint_url", "is", null)
      .order("last_heartbeat_at", { ascending: false })
      .limit(1)
      .maybeSingle();
    if (w?.endpoint_url) targetUrl = String(w.endpoint_url);
  }
  if (!targetUrl) return false;

  const secret = Deno.env.get("AGENTHUB_WORKER_CALLBACK_SECRET") ?? "";
  const bodyStr = JSON.stringify(payload);
  try {
    const sig = await signHmac(secret, bodyStr);
    const resp = await fetch(`${targetUrl.replace(/\/+$/, "")}${path}`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-AgentHub-Signature": sig,
      },
      body: bodyStr,
      signal: AbortSignal.timeout(8000),
    });
    return resp.ok;
  } catch {
    return false;
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return errorResponse("Method not allowed", 405);

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return errorResponse("Missing Authorization header", 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const publishableKey = Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY") ?? "";

  const supabaseUser = createClient(supabaseUrl, publishableKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: authErr } = await supabaseUser.auth.getUser();
  if (authErr || !userData.user) return errorResponse("Unauthorized", 401);
  const userId = userData.user.id;

  let body: ManagePromptPayload;
  try {
    body = await req.json();
  } catch {
    return errorResponse("Invalid JSON body", 400);
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceKey);

  if (body.action === "enqueue") {
    const text = (body.prompt_text ?? "").trim();
    if (!body.task_id || !text) {
      return errorResponse("task_id and non-empty prompt_text are required", 400);
    }

    const { data: task, error: tErr } = await supabaseUser
      .from("tasks")
      .select("*")
      .eq("id", body.task_id)
      .single();
    if (tErr || !task) return errorResponse("Task not found or access denied", 404);
    if (body.window_id && task.window_id && String(body.window_id) !== String(task.window_id)) {
      return errorResponse("Window mismatch: target session belongs to a different Antigravity window.", 403);
    }
    if (body.acp_session_id && task.antigravity_session_id && String(body.acp_session_id) !== String(task.antigravity_session_id)) {
      return errorResponse("Session mismatch: prompt targeted a different ACP session ID.", 403);
    }

    const { data: lastQueue } = await supabaseUser
      .from("prompt_queue")
      .select("position")
      .eq("task_id", task.id)
      .order("position", { ascending: false })
      .limit(1)
      .maybeSingle();

    const nextPos = Number(lastQueue?.position ?? 0) + 1;
    const { data: queuedRow, error: qErr } = await supabaseUser
      .from("prompt_queue")
      .insert({
        user_id: userId,
        workspace_profile_id: task.workspace_profile_id ?? null,
        local_workspace_id: body.local_workspace_id ?? task.local_workspace_id ?? null,
        window_id: body.window_id ?? task.window_id ?? null,
        acp_session_id: body.acp_session_id ?? task.antigravity_session_id ?? null,
        task_id: task.id,
        prompt_text: text,
        status: "QUEUED",
        position: nextPos,
      })
      .select()
      .single();
    if (qErr) return errorResponse(qErr.message, 400);

    // Record inside conversation transcript so no instruction is ever lost
    await supabaseUser.from("task_messages").insert({
      task_id: task.id,
      user_id: userId,
      sender: "user",
      author_label: "You",
      body: text,
      revision_tag: Number(task.revision_count ?? 1) + 1,
    });

    const activeStatuses = new Set([
      "STARTING",
      "CLONING",
      "CODING",
      "WAITING_PERMISSION",
      "TESTING",
      "BUILDING_PREVIEW",
      "REVISION_REQUESTED",
      "PUSHING",
    ]);

    let dispatched = false;
    const statusStr = String(task.status);
    if (statusStr === "QUEUED") {
      dispatched = await notifyPersistentWorker(supabaseAdmin, task.worker_id, "/dispatch", {
        task_id: task.id,
        local_workspace_id: task.local_workspace_id ?? null,
        window_id: task.window_id ?? null,
        acp_session_id: task.antigravity_session_id ?? null,
        action: "start",
        pr_title: task.title,
        pr_body: "",
      });
    } else if (!activeStatuses.has(statusStr)) {
      await supabaseAdmin
        .from("tasks")
        .update({
          status: "REVISION_REQUESTED",
          is_paused: false,
          revision_count: Number(task.revision_count ?? 1) + 1,
          progress: 0.25,
        })
        .eq("id", task.id);

      dispatched = await notifyPersistentWorker(supabaseAdmin, task.worker_id, "/dispatch", {
        task_id: task.id,
        local_workspace_id: task.local_workspace_id ?? null,
        window_id: task.window_id ?? null,
        acp_session_id: task.antigravity_session_id ?? null,
        action: "revise",
        pr_title: task.title,
        pr_body: "",
      });
    } else {
      await notifyPersistentWorker(supabaseAdmin, task.worker_id, "/task-control", {
        task_id: task.id,
        window_id: task.window_id ?? null,
        acp_session_id: task.antigravity_session_id ?? null,
        control: "prompt_enqueued",
        prompt_id: queuedRow.id,
      });
    }

    return jsonResponse({ prompt: queuedRow, dispatched }, 201);
  }

  if (body.action === "update") {
    const text = (body.prompt_text ?? "").trim();
    if (!body.prompt_id || !text) {
      return errorResponse("prompt_id and prompt_text are required", 400);
    }
    const { data: updated, error: uErr } = await supabaseUser
      .from("prompt_queue")
      .update({ prompt_text: text })
      .eq("id", body.prompt_id)
      .eq("status", "QUEUED")
      .select()
      .single();
    if (uErr || !updated) {
      return errorResponse(uErr?.message ?? "Only QUEUED prompts can be edited.", 409);
    }
    return jsonResponse({ prompt: updated });
  }

  if (body.action === "cancel") {
    if (!body.prompt_id) return errorResponse("prompt_id is required", 400);
    const { data: cancelled, error: cErr } = await supabaseUser
      .from("prompt_queue")
      .update({ status: "CANCELLED" })
      .eq("id", body.prompt_id)
      .eq("status", "QUEUED")
      .select()
      .single();
    if (cErr || !cancelled) {
      return errorResponse(cErr?.message ?? "Only QUEUED prompts can be cancelled safely.", 409);
    }
    return jsonResponse({ prompt: cancelled });
  }

  if (body.action === "pause" || body.action === "resume") {
    if (!body.task_id) return errorResponse("task_id is required", 400);
    const { data: task, error: tErr } = await supabaseUser
      .from("tasks")
      .select("*")
      .eq("id", body.task_id)
      .single();
    if (tErr || !task) return errorResponse("Task not found or access denied", 404);

    if (body.action === "pause") {
      const { data: updated } = await supabaseUser
        .from("tasks")
        .update({ is_paused: true, status: "PAUSED" })
        .eq("id", task.id)
        .select()
        .single();
      const workerNotified = await notifyPersistentWorker(supabaseAdmin, task.worker_id, "/task-control", {
        task_id: task.id,
        control: "pause",
      });
      return jsonResponse({ task: updated, worker_notified: workerNotified });
    }

    const { data: updated } = await supabaseUser
      .from("tasks")
      .update({ is_paused: false, status: "REVISION_REQUESTED", progress: 0.3 })
      .eq("id", task.id)
      .select()
      .single();
    const workerNotified = await notifyPersistentWorker(supabaseAdmin, task.worker_id, "/dispatch", {
      task_id: task.id,
      action: "revise",
    });
    return jsonResponse({ task: updated, worker_notified: workerNotified });
  }

  return errorResponse("Unsupported action", 400);
});
