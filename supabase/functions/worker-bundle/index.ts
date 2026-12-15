import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { decryptSecretJson } from "../_shared/crypto-vault.ts";
import { verifyHmacSha256 } from "../_shared/security.ts";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return errorResponse("Method not allowed", 405);

  const secret = Deno.env.get("AGENTHUB_WORKER_CALLBACK_SECRET") ?? Deno.env.get("AGENTHUB_TOKEN") ?? "";
  const rawBody = await req.text();
  const signature = req.headers.get("X-AgentHub-Signature");

  const valid = await verifyHmacSha256(secret, rawBody, signature);
  if (!valid) {
    return errorResponse("Invalid worker signature", 401);
  }

  let body: { task_id?: string; permission_request_id?: string };
  try {
    body = JSON.parse(rawBody);
  } catch {
    return errorResponse("Invalid JSON", 400);
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY") ?? "",
  );

  if (body.permission_request_id) {
    const { data: permission, error: pErr } = await supabase
      .from("permission_requests")
      .select("*")
      .eq("id", body.permission_request_id)
      .maybeSingle();
    if (pErr) return errorResponse(pErr.message, 400);
    return jsonResponse({ permission });
  }

  if (!body.task_id) return errorResponse("task_id is required", 400);

  const { data: task, error: taskErr } = await supabase
    .from("tasks")
    .select("*")
    .eq("id", body.task_id)
    .single();
  if (taskErr || !task) return errorResponse("Task not found", 404);

  let repository = null;
  if (task.repository_id) {
    const { data } = await supabase
      .from("repositories")
      .select("*")
      .eq("id", task.repository_id)
      .maybeSingle();
    repository = data;
  }

  let localWorkspace = null;
  if (task.local_workspace_id) {
    const { data } = await supabase
      .from("cloud_workspaces")
      .select("*")
      .eq("id", task.local_workspace_id)
      .maybeSingle();
    localWorkspace = data;
  }

  let installation = null;
  if (repository?.installation_id) {
    const { data } = await supabase
      .from("github_installations")
      .select("*")
      .eq("id", repository.installation_id)
      .single();
    installation = data;
  }

  const { data: messages } = await supabase
    .from("task_messages")
    .select("*")
    .eq("task_id", task.id)
    .order("created_at", { ascending: true });

  let projectMemory = null;
  if (task.repository_id) {
    const memQuery = supabase
      .from("project_memories")
      .select("summary, conventions, recent_decisions")
      .eq("repository_id", task.repository_id);
    if (task.workspace_profile_id) {
      memQuery.eq("workspace_profile_id", task.workspace_profile_id);
    } else {
      memQuery.eq("user_id", task.user_id);
    }
    const { data: mem } = await memQuery.maybeSingle();
    projectMemory = mem;
  }

  // Decrypt task-specific Antigravity credential if bound to an antigravity_accounts record
  let antigravityCredentials: Record<string, unknown> | null = null;
  if (task.antigravity_account_id) {
    const { data: acct } = await supabase
      .from("antigravity_accounts")
      .select("id, label, auth_mode, account_identity, auth_status")
      .eq("id", task.antigravity_account_id)
      .single();

    if (!acct || acct.auth_status !== "connected") {
      return errorResponse("Selected Antigravity account is disconnected or expired.", 409);
    }

    if (acct.auth_mode === "agy_cli_session") {
      // Host-bound agy CLI OAuth session lives strictly inside the persistent worker OS keyring.
      // Raw OAuth tokens are never extracted or stored in account_credentials.
      antigravityCredentials = {
        account_id: acct.id,
        label: acct.label,
        auth_mode: acct.auth_mode,
        account_identity: acct.account_identity,
        secret: null,
      };
    } else {
      const { data: cred } = await supabase
        .from("account_credentials")
        .select("encrypted_payload")
        .eq("account_type", "antigravity")
        .eq("account_id", acct.id)
        .maybeSingle();
      if (!cred) {
        return errorResponse("Encrypted credentials missing for selected Antigravity account.", 409);
      }
      const decrypted = await decryptSecretJson(String(cred.encrypted_payload));
      antigravityCredentials = {
        account_id: acct.id,
        label: acct.label,
        auth_mode: acct.auth_mode,
        secret: decrypted.secret,
      };
    }
  }

  // Decrypt task-specific GitHub token if bound to a per-profile github_connections record
  let githubToken: string | null = null;
  const ghConnId = task.github_connection_id ?? repository?.github_connection_id ?? null;
  if (ghConnId) {
    const { data: ghConn } = await supabase
      .from("github_connections")
      .select("id, auth_status")
      .eq("id", ghConnId)
      .single();
    if (!ghConn || ghConn.auth_status !== "connected") {
      return errorResponse("Selected GitHub connection is disconnected or expired.", 409);
    }
    const { data: cred } = await supabase
      .from("account_credentials")
      .select("encrypted_payload")
      .eq("account_type", "github")
      .eq("account_id", ghConn.id)
      .maybeSingle();
    if (cred) {
      const decrypted = await decryptSecretJson(String(cred.encrypted_payload));
      githubToken = String(decrypted.token ?? "");
    }
  }

  const { data: queuedPrompts } = await supabase
    .from("prompt_queue")
    .select("*")
    .eq("task_id", task.id)
    .eq("status", "QUEUED")
    .order("position", { ascending: true })
    .order("created_at", { ascending: true });

  const { data: pendingPermissions } = await supabase
    .from("permission_requests")
    .select("*")
    .eq("task_id", task.id)
    .eq("status", "PENDING")
    .order("created_at", { ascending: true });

  return jsonResponse({
    task,
    repository,
    localWorkspace,
    installation,
    messages: messages ?? [],
    queuedPrompts: queuedPrompts ?? [],
    pendingPermissions: pendingPermissions ?? [],
    projectMemory,
    antigravityCredentials,
    githubToken,
  });
});
