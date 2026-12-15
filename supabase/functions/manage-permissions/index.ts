import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";

interface PermissionPayload {
  action: "decide" | "list";
  permission_request_id?: string;
  task_id?: string;
  local_workspace_id?: string;
  window_id?: string;
  acp_session_id?: string;
  decision?: "ACCEPTED" | "REJECTED";
  decision_option_id?: string;
  note?: string;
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

  let body: PermissionPayload;
  try {
    body = await req.json();
  } catch {
    return errorResponse("Invalid JSON body", 400);
  }

  if (body.action === "list") {
    const q = supabaseUser
      .from("permission_requests")
      .select("*")
      .order("created_at", { ascending: false })
      .limit(100);
    if (body.task_id) q.eq("task_id", body.task_id);
    const { data, error } = await q;
    if (error) return errorResponse(error.message, 400);
    return jsonResponse({ permissions: data ?? [] });
  }

  if (body.action !== "decide" || !body.permission_request_id || !body.decision) {
    return errorResponse("action='decide', permission_request_id, and decision are required", 400);
  }
  if (!["ACCEPTED", "REJECTED"].includes(body.decision)) {
    return errorResponse("decision must be ACCEPTED or REJECTED", 400);
  }

  // Strictly validate ownership via RLS first.
  const { data: permRow, error: permErr } = await supabaseUser
    .from("permission_requests")
    .select("*")
    .eq("id", body.permission_request_id)
    .single();
  if (permErr || !permRow) {
    return errorResponse("Permission request not found or access denied", 404);
  }
  if (permRow.status !== "PENDING") {
    return errorResponse(`Duplicate decision rejected: request is already ${permRow.status}.`, 409);
  }
  if (body.task_id && String(body.task_id) !== String(permRow.task_id)) {
    return errorResponse("Permission routing mismatch: task_id does not match requesting session.", 403);
  }
  if (body.window_id && permRow.window_id && String(body.window_id) !== String(permRow.window_id)) {
    return errorResponse("Permission routing mismatch: window_id does not match requesting window.", 403);
  }
  if (body.acp_session_id && permRow.acp_session_id && String(body.acp_session_id) !== String(permRow.acp_session_id)) {
    return errorResponse("Permission routing mismatch: acp_session_id does not match requesting session.", 403);
  }

  const options = Array.isArray(permRow.options) ? (permRow.options as Array<Record<string, unknown>>) : [];
  let chosenOptionId = body.decision_option_id ?? null;
  if (!chosenOptionId) {
    const matchKind = body.decision === "ACCEPTED" ? "allow" : "reject";
    const found = options.find((o) => String(o.kind ?? "").toLowerCase().includes(matchKind));
    chosenOptionId = found?.optionId ? String(found.optionId) : body.decision === "ACCEPTED" ? "allow" : "deny";
  }

  const nowIso = new Date().toISOString();
  const { data: updated, error: updErr } = await supabaseUser
    .from("permission_requests")
    .update({
      status: body.decision,
      decision_option_id: chosenOptionId,
      decision_note: body.note ?? null,
      decided_by: userId,
      decided_at: nowIso,
    })
    .eq("id", permRow.id)
    .eq("status", "PENDING")
    .select()
    .single();

  if (updErr || !updated) {
    return errorResponse(updErr?.message ?? "Permission was already decided concurrently.", 409);
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceKey);

  await supabaseAdmin.from("audit_events").insert({
    user_id: userId,
    workspace_profile_id: permRow.workspace_profile_id ?? null,
    event_type: `permission_request.${body.decision.toLowerCase()}`,
    resource_type: "permission_requests",
    resource_id: permRow.id,
    metadata: {
      task_id: permRow.task_id,
      tool_name: permRow.tool_name,
      command_line: permRow.command_line,
      decision_option_id: chosenOptionId,
    },
  });

  await supabaseAdmin.from("task_logs").insert({
    task_id: permRow.task_id,
    user_id: userId,
    stage: "CODING",
    severity: body.decision === "ACCEPTED" ? "PASS" : "WARN",
    entry_kind: "log",
    message: `User ${body.decision} permission for ${permRow.tool_name}: ${permRow.action_title}`,
    metadata: { permission_request_id: permRow.id, decision_option_id: chosenOptionId },
  });

  // Check if any other PENDING permissions remain on this task; if not, restore status to CODING
  const { count: remainingPending } = await supabaseAdmin
    .from("permission_requests")
    .select("id", { count: "exact", head: true })
    .eq("task_id", permRow.task_id)
    .eq("status", "PENDING");

  if ((remainingPending ?? 0) === 0) {
    await supabaseAdmin
      .from("tasks")
      .update({ status: "CODING" })
      .eq("id", permRow.task_id)
      .eq("status", "WAITING_PERMISSION");
  }

  // Wake persistent worker immediately over HMAC if worker endpoint is reachable
  const { data: taskRow } = await supabaseAdmin
    .from("tasks")
    .select("worker_id")
    .eq("id", permRow.task_id)
    .single();

  let workerNotified = false;
  if (taskRow?.worker_id) {
    const { data: worker } = await supabaseAdmin
      .from("cloud_workers")
      .select("endpoint_url, status")
      .eq("id", taskRow.worker_id)
      .maybeSingle();
    if (worker?.endpoint_url && ["online", "busy"].includes(String(worker.status))) {
      const callbackSecret = Deno.env.get("AGENTHUB_WORKER_CALLBACK_SECRET") ?? "";
      const payloadStr = JSON.stringify({
        permission_request_id: permRow.id,
        task_id: permRow.task_id,
        local_workspace_id: permRow.local_workspace_id ?? null,
        window_id: permRow.window_id ?? null,
        acp_session_id: permRow.acp_session_id ?? null,
        tool_call_id: permRow.tool_call_id,
        rpc_request_id: permRow.rpc_request_id,
        decision: body.decision,
        decision_option_id: chosenOptionId,
        decided_at: nowIso,
      });
      try {
        const sig = await signHmac(callbackSecret, payloadStr);
        const resp = await fetch(`${String(worker.endpoint_url).replace(/\/+$/, "")}/permission-decision`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "X-AgentHub-Signature": sig,
          },
          body: payloadStr,
        });
        workerNotified = resp.ok;
      } catch {
        // Persistent worker also polls permission_requests reliably while awaiting decision.
      }
    }
  }

  return jsonResponse({ permission: updated, worker_notified: workerNotified });
});
