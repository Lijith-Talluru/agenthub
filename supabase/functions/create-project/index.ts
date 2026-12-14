import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { decryptSecretJson } from "../_shared/crypto-vault.ts";

interface CreateProjectPayload {
  workspace_profile_id: string;
  github_connection_id?: string;
  antigravity_account_id?: string;
  name: string;
  description?: string;
  organization?: string;
  is_private?: boolean;
  technology?: string;
  initial_prompt: string;
  execution_target?: "github_actions" | "container_worker";
  authorize_push?: boolean;
  queue_local_clone?: boolean;
}

function normalizeFramework(tech?: string): string {
  const value = (tech ?? "").toLowerCase();
  if (value.includes("vite")) return "Vite";
  if (value.includes("react")) return "React";
  if (value.includes("astro")) return "Astro";
  if (value.includes("swift") || value.includes("ios")) return "Swift / iOS";
  if (value.includes("python") || value.includes("fastapi") || value.includes("django") || value.includes("flask")) {
    return "Python API";
  }
  if (value.includes("node") || value.includes("express")) return "Node API";
  if (value.includes("full")) return "Full-Stack";
  return "Next.js";
}

function sanitizeRepoSlug(raw: string): string {
  return raw
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9._-]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 80);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return errorResponse("Method not allowed", 405);

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return errorResponse("Missing Authorization header", 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const supabaseKey = Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY") ?? "";

  const supabase = createClient(supabaseUrl, supabaseKey, {
    global: { headers: { Authorization: authHeader } },
  });

  const { data: userData, error: authError } = await supabase.auth.getUser();
  if (authError || !userData.user) return errorResponse("Unauthorized", 401);

  let body: CreateProjectPayload;
  try {
    body = await req.json();
  } catch {
    return errorResponse("Invalid JSON body", 400);
  }

  const repoSlug = sanitizeRepoSlug(body.name ?? "");
  const promptText = (body.initial_prompt ?? "").trim();
  if (!body.workspace_profile_id || !repoSlug || !promptText) {
    return errorResponse("workspace_profile_id, valid project name, and initial_prompt are required.", 400);
  }

  // Validate profile ownership strictly under RLS
  const { data: profile, error: profErr } = await supabase
    .from("workspace_profiles")
    .select("*")
    .eq("id", body.workspace_profile_id)
    .single();
  if (profErr || !profile) return errorResponse("Workspace profile not found or access denied.", 404);

  const ghConnId = body.github_connection_id ?? profile.default_github_connection_id;
  if (!ghConnId) return errorResponse("Select or connect a GitHub account in this profile first.", 400);

  const { data: ghConn, error: ghErr } = await supabase
    .from("github_connections")
    .select("*")
    .eq("id", ghConnId)
    .eq("workspace_profile_id", profile.id)
    .single();
  if (ghErr || !ghConn || ghConn.auth_status !== "connected") {
    return errorResponse("Selected GitHub account is missing or disconnected.", 409);
  }

  const agAccountId = body.antigravity_account_id ?? profile.default_antigravity_account_id;
  if (!agAccountId) return errorResponse("Connect an Antigravity account in this profile first.", 400);

  const { data: agAccount, error: agErr } = await supabase
    .from("antigravity_accounts")
    .select("*")
    .eq("id", agAccountId)
    .eq("workspace_profile_id", profile.id)
    .single();
  if (agErr || !agAccount || agAccount.auth_status !== "connected") {
    return errorResponse("Selected Antigravity account is missing, disconnected, or expired.", 409);
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceKey);
  const { data: ghCred } = await supabaseAdmin
    .from("account_credentials")
    .select("encrypted_payload")
    .eq("account_type", "github")
    .eq("account_id", ghConn.id)
    .maybeSingle();

  const decrypted = ghCred ? await decryptSecretJson(String(ghCred.encrypted_payload)) : {};
  const ghToken = String(decrypted.token ?? "");
  if (!ghToken) {
    return errorResponse("Stored GitHub token not found; reconnect GitHub in this profile.", 409);
  }

  // Create real GitHub repository via GitHub REST API
  const org = (body.organization ?? "").trim();
  const createRepoUrl = org
    ? `https://api.github.com/orgs/${encodeURIComponent(org)}/repos`
    : "https://api.github.com/user/repos";

  const ghCreateResp = await fetch(createRepoUrl, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${ghToken}`,
      Accept: "application/vnd.github+json",
      "Content-Type": "application/json",
      "User-Agent": "AgentHub-Create-Project",
    },
    body: JSON.stringify({
      name: repoSlug,
      description: (body.description ?? "").trim() || `Created from AgentHub (${body.technology ?? "Web App"})`,
      private: body.is_private !== false,
      auto_init: true,
    }),
  });

  if (!ghCreateResp.ok) {
    const errText = await ghCreateResp.text();
    return errorResponse(`GitHub repository creation failed (${ghCreateResp.status}): ${errText.slice(0, 300)}`, ghCreateResp.status >= 400 && ghCreateResp.status < 500 ? ghCreateResp.status : 502);
  }

  const ghRepo = await ghCreateResp.json();
  const framework = normalizeFramework(body.technology);
  const defaultBranch = String(ghRepo.default_branch ?? "main");
  const ownerLogin = String(ghRepo.owner?.login ?? ghConn.github_account_login);
  const fullName = String(ghRepo.full_name ?? `${ownerLogin}/${repoSlug}`);
  const cloneUrl = String(ghRepo.clone_url ?? `https://github.com/${fullName}.git`);

  // Persist repository under the user's workspace profile
  const { data: repoRow, error: repoInsertErr } = await supabaseAdmin
    .from("repositories")
    .insert({
      user_id: userData.user.id,
      workspace_profile_id: profile.id,
      github_connection_id: ghConn.id,
      github_repo_id: Number(ghRepo.id),
      owner: ownerLogin,
      name: String(ghRepo.name ?? repoSlug),
      default_branch: defaultBranch,
      framework,
      is_private: Boolean(ghRepo.private ?? (body.is_private !== false)),
      default_provider: "AntigravitySDKProvider",
      last_synced_at: new Date().toISOString(),
    })
    .select("*")
    .single();
  if (repoInsertErr || !repoRow) {
    return errorResponse(repoInsertErr?.message ?? "Failed to record created repository", 400);
  }

  // Create persistent cloud workspace record
  const { data: workspaceRow } = await supabaseAdmin
    .from("cloud_workspaces")
    .upsert(
      {
        user_id: userData.user.id,
        workspace_profile_id: profile.id,
        repository_id: repoRow.id,
        workspace_path: `/workspaces/${fullName}`,
        current_branch: defaultBranch,
        status: "PROVISIONING",
        last_active_at: new Date().toISOString(),
      },
      { onConflict: "user_id,repository_id" },
    )
    .select("*")
    .single();

  // Queue local clone request for Desktop Companion
  let cloneReqRow = null;
  if (body.queue_local_clone !== false) {
    const { data: insertedCloneReq } = await supabaseAdmin
      .from("local_clone_requests")
      .insert({
        user_id: userData.user.id,
        workspace_profile_id: profile.id,
        repository_id: repoRow.id,
        repo_full_name: fullName,
        clone_url: cloneUrl,
        default_branch: defaultBranch,
        target_folder_suggestion: String(repoRow.name),
        status: "PENDING",
      })
      .select("*")
      .single();
    cloneReqRow = insertedCloneReq;
  }

  // Create initial coding task powered by AntigravitySDKProvider
  const featureBranch = `agenthub/bootstrap-${crypto.randomUUID().slice(0, 6)}`;
  const executionTarget = body.execution_target === "container_worker" ? "container_worker" : "github_actions";
  const taskTitle = `Initialize ${repoRow.name} (${body.technology ?? framework})`;

  const { data: taskRow, error: taskErr } = await supabaseAdmin
    .from("tasks")
    .insert({
      user_id: userData.user.id,
      workspace_profile_id: profile.id,
      repository_id: repoRow.id,
      repository_name: fullName,
      title: taskTitle,
      base_branch: defaultBranch,
      feature_branch: featureBranch,
      provider_kind: "AntigravitySDKProvider",
      selected_model: "antigravity-agent-sdk-v1",
      antigravity_account_id: agAccount.id,
      github_connection_id: ghConn.id,
      execution_target: executionTarget,
      authorize_push: Boolean(body.authorize_push ?? false),
      status: "QUEUED",
      progress: 0.05,
    })
    .select("*")
    .single();
  if (taskErr || !taskRow) {
    return errorResponse(taskErr?.message ?? "Failed to create bootstrap task", 400);
  }

  const enrichedPrompt = body.technology
    ? `[Target Stack: ${body.technology}]\n[Description: ${(body.description ?? "").trim() || "None"}]\n\n${promptText}`
    : promptText;

  await supabaseAdmin.from("task_messages").insert({
    task_id: taskRow.id,
    user_id: userData.user.id,
    sender: "user",
    author_label: "You",
    body: enrichedPrompt,
    revision_tag: 1,
  });

  await supabaseAdmin.from("task_logs").insert({
    task_id: taskRow.id,
    user_id: userData.user.id,
    stage: "QUEUED",
    severity: "STEP",
    entry_kind: "log",
    message: `Created GitHub repository ${fullName}, initialized cloud workspace, and queued AntigravitySDKProvider.`,
  });

  await supabaseAdmin.from("audit_events").insert({
    user_id: userData.user.id,
    workspace_profile_id: profile.id,
    event_type: "project.created",
    resource_type: "repositories",
    resource_id: repoRow.id,
    metadata: {
      repo_full_name: fullName,
      task_id: taskRow.id,
      antigravity_account_id: agAccount.id,
      github_connection_id: ghConn.id,
      execution_target: executionTarget,
    },
  });

  // Trigger cloud worker dispatch cleanly
  let dispatched = false;
  if (executionTarget === "container_worker") {
    const { data: worker } = await supabaseAdmin
      .from("cloud_workers")
      .select("*")
      .in("worker_kind", ["docker_container", "persistent_vm"])
      .eq("status", "online")
      .not("endpoint_url", "is", null)
      .order("last_heartbeat_at", { ascending: false })
      .limit(1)
      .maybeSingle();

    if (worker?.endpoint_url) {
      const callbackSecret = Deno.env.get("AGENTHUB_WORKER_CALLBACK_SECRET") ?? "";
      const payloadStr = JSON.stringify({
        task_id: taskRow.id,
        action: "start",
        pr_title: taskTitle,
        pr_body: "",
      });
      const hmacKey = await crypto.subtle.importKey(
        "raw",
        new TextEncoder().encode(callbackSecret),
        { name: "HMAC", hash: "SHA-256" },
        false,
        ["sign"],
      );
      const sigBuf = await crypto.subtle.sign("HMAC", hmacKey, new TextEncoder().encode(payloadStr));
      const sigHex = Array.from(new Uint8Array(sigBuf)).map((b) => b.toString(16).padStart(2, "0")).join("");
      const vmResp = await fetch(`${String(worker.endpoint_url).replace(/\/+$/, "")}/dispatch`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-AgentHub-Signature": `sha256=${sigHex}`,
        },
        body: payloadStr,
      });
      if (vmResp.ok) {
        dispatched = true;
        await supabaseAdmin.from("tasks").update({ worker_id: worker.id }).eq("id", taskRow.id);
      }
    }
  } else {
    const workerRepo = Deno.env.get("AGENTHUB_WORKER_REPO");
    const workerWorkflow = Deno.env.get("AGENTHUB_WORKER_WORKFLOW") ?? "agenthub-worker.yml";
    const workerRef = Deno.env.get("AGENTHUB_WORKER_REF") ?? "main";
    const dispatchToken =
      Deno.env.get("GITHUB_WORKER_DISPATCH_TOKEN") ??
      Deno.env.get("GITHUB_REPO_TOKEN") ??
      Deno.env.get("AGENTHUB_TOKEN");

    if (workerRepo && dispatchToken) {
      const ghDispatchResp = await fetch(
        `https://api.github.com/repos/${workerRepo}/actions/workflows/${workerWorkflow}/dispatches`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${dispatchToken}`,
            Accept: "application/vnd.github+json",
            "Content-Type": "application/json",
            "User-Agent": "AgentHub-Create-Project-Dispatch",
          },
          body: JSON.stringify({
            ref: workerRef,
            inputs: {
              task_id: taskRow.id,
              action: "start",
              pr_title: taskTitle,
              pr_body: "",
            },
          }),
        },
      );
      dispatched = ghDispatchResp.ok;
    }
  }

  return jsonResponse({
    repository: repoRow,
    cloud_workspace: workspaceRow,
    local_clone_request: cloneReqRow,
    task: taskRow,
    dispatched,
  }, 201);
});
