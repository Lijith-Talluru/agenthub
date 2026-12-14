import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { decryptSecretJson, encryptSecretJson, maskCredential } from "../_shared/crypto-vault.ts";

type ManageAction =
  | "connect_antigravity"
  | "validate_antigravity"
  | "disconnect_antigravity"
  | "connect_github"
  | "disconnect_github";

interface ManageAccountPayload {
  action: ManageAction;
  workspace_profile_id: string;
  account_id?: string;
  label?: string;
  auth_mode?: "gemini_api_key" | "vertex_express_key" | "agy_cli_session" | "cloud_adc";
  credential_secret?: string;
  connection_mode?: "oauth_token" | "fine_grained_pat" | "github_app";
  github_token?: string;
  github_installation_id?: number;
}

async function verifyAntigravityCredential(
  authMode: string,
  secret: string,
): Promise<{ valid: boolean; identity: string; error?: string }> {
  const trimmed = secret.trim();
  if (!trimmed) {
    return { valid: false, identity: "", error: "Credential cannot be empty." };
  }

  if (authMode === "gemini_api_key") {
    if (trimmed.startsWith("AQ.")) {
      return {
        valid: false,
        identity: maskCredential(trimmed),
        error: "Keys starting with 'AQ.' are Vertex AI Express keys (requiring GCP billing). Use a free Google AI Studio key ('AIza...') for $0 remote SDK execution.",
      };
    }
    try {
      const resp = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models?pageSize=1&key=${encodeURIComponent(trimmed)}`,
      );
      if (resp.ok) {
        return { valid: true, identity: `AI Studio Key (${maskCredential(trimmed)})` };
      }
      const errText = await resp.text();
      return {
        valid: false,
        identity: maskCredential(trimmed),
        error: `Google AI Studio rejected the key (${resp.status}): ${errText.slice(0, 180)}`,
      };
    } catch (err) {
      return { valid: false, identity: maskCredential(trimmed), error: String(err) };
    }
  }

  if (authMode === "vertex_express_key") {
    if (!trimmed.startsWith("AQ.")) {
      return { valid: false, identity: "", error: "Vertex Express keys must start with 'AQ.'." };
    }
    try {
      const resp = await fetch(
        `https://aiplatform.googleapis.com/v1/publishers/google/models?pageSize=1&key=${encodeURIComponent(trimmed)}`,
      );
      if (resp.ok) {
        return { valid: true, identity: `Vertex Express (${maskCredential(trimmed)})` };
      }
      const errText = await resp.text();
      return {
        valid: false,
        identity: maskCredential(trimmed),
        error: `Vertex AI rejected the AQ. key (${resp.status}): ${errText.slice(0, 220)}`,
      };
    } catch (err) {
      return { valid: false, identity: maskCredential(trimmed), error: String(err) };
    }
  }

  if (authMode === "agy_cli_session") {
    return {
      valid: false,
      identity: "",
      error:
        "Personal Google Account OAuth tokens from local Antigravity OS keyrings cannot be extracted or used in shared remote cloud workers, and Antigravity Remote Agents excludes the Free plan. Use a free Google AI Studio API key ($0, AIza...) with the official google-antigravity SDK, or run `agy remote-control start` on your own always-on host.",
    };
  }

  if (authMode === "cloud_adc") {
    try {
      const parsed = JSON.parse(trimmed);
      if (parsed?.type !== "authorized_user" && parsed?.type !== "service_account") {
        return { valid: false, identity: "", error: "ADC JSON must be authorized_user or service_account." };
      }
      const identity = String(parsed.client_email ?? parsed.project_id ?? "Google Cloud ADC");
      return { valid: true, identity };
    } catch {
      return { valid: false, identity: "", error: "Invalid Google Cloud ADC JSON payload." };
    }
  }

  return { valid: false, identity: "", error: `Unsupported auth_mode: ${authMode}` };
}

async function verifyGitHubToken(token: string): Promise<{
  valid: boolean;
  login?: string;
  accountId?: number;
  avatarUrl?: string;
  scopes?: string[];
  error?: string;
}> {
  try {
    const resp = await fetch("https://api.github.com/user", {
      headers: {
        Authorization: `Bearer ${token.trim()}`,
        Accept: "application/vnd.github+json",
        "User-Agent": "AgentHub-Account-Check",
      },
    });
    if (!resp.ok) {
      const text = await resp.text();
      return { valid: false, error: `GitHub rejected token (${resp.status}): ${text.slice(0, 180)}` };
    }
    const user = await resp.json();
    const scopesHeader = resp.headers.get("x-oauth-scopes") ?? "";
    const scopes = scopesHeader.split(",").map((s) => s.trim()).filter(Boolean);
    return {
      valid: true,
      login: String(user.login ?? ""),
      accountId: typeof user.id === "number" ? user.id : undefined,
      avatarUrl: typeof user.avatar_url === "string" ? user.avatar_url : undefined,
      scopes,
    };
  } catch (err) {
    return { valid: false, error: String(err) };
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

  let body: ManageAccountPayload;
  try {
    body = await req.json();
  } catch {
    return errorResponse("Invalid JSON body", 400);
  }

  if (!body.action || !body.workspace_profile_id) {
    return errorResponse("action and workspace_profile_id are required", 400);
  }

  // Strictly validate profile ownership under RLS first.
  const { data: profile, error: profErr } = await supabaseUser
    .from("workspace_profiles")
    .select("*")
    .eq("id", body.workspace_profile_id)
    .single();
  if (profErr || !profile) {
    return errorResponse("Workspace profile not found or access denied", 404);
  }

  const supabaseAdmin = createClient(supabaseUrl, serviceKey);

  if (body.action === "connect_antigravity") {
    const label = (body.label ?? "").trim();
    const authMode = body.auth_mode ?? "gemini_api_key";
    const secret = (body.credential_secret ?? "").trim();
    if (!label || !secret) {
      return errorResponse("label and credential_secret are required", 400);
    }

    const verification = await verifyAntigravityCredential(authMode, secret);
    if (!verification.valid) {
      return errorResponse(verification.error ?? "Antigravity credential verification failed", 400);
    }

    const encrypted = await encryptSecretJson({ auth_mode: authMode, secret });

    let accountRow: Record<string, unknown> | null = null;
    if (body.account_id) {
      const { data: existing, error: exErr } = await supabaseAdmin
        .from("antigravity_accounts")
        .update({
          label,
          auth_mode: authMode,
          account_identity: verification.identity,
          auth_status: "connected",
          last_validated_at: new Date().toISOString(),
          last_error: null,
        })
        .eq("id", body.account_id)
        .eq("user_id", userId)
        .eq("workspace_profile_id", profile.id)
        .select()
        .single();
      if (exErr) return errorResponse(exErr.message, 400);
      accountRow = existing;
    } else {
      const { data: created, error: insErr } = await supabaseAdmin
        .from("antigravity_accounts")
        .insert({
          user_id: userId,
          workspace_profile_id: profile.id,
          label,
          auth_mode: authMode,
          account_identity: verification.identity,
          auth_status: "connected",
          last_validated_at: new Date().toISOString(),
        })
        .select()
        .single();
      if (insErr) return errorResponse(insErr.message, 400);
      accountRow = created;
    }

    const accountId = String(accountRow!.id);
    const { error: vaultErr } = await supabaseAdmin
      .from("account_credentials")
      .upsert(
        {
          user_id: userId,
          workspace_profile_id: profile.id,
          account_type: "antigravity",
          account_id: accountId,
          encrypted_payload: encrypted,
          key_version: 1,
        },
        { onConflict: "account_type,account_id" },
      );
    if (vaultErr) return errorResponse(vaultErr.message, 500);

    if (!profile.default_antigravity_account_id) {
      await supabaseAdmin
        .from("workspace_profiles")
        .update({ default_antigravity_account_id: accountId })
        .eq("id", profile.id);
    }

    await supabaseAdmin.from("audit_events").insert({
      user_id: userId,
      workspace_profile_id: profile.id,
      event_type: "antigravity_account.connected",
      resource_type: "antigravity_accounts",
      resource_id: accountId,
      metadata: { auth_mode: authMode, identity: verification.identity },
    });

    return jsonResponse({ account: accountRow });
  }

  if (body.action === "validate_antigravity") {
    if (!body.account_id) return errorResponse("account_id is required", 400);
    const { data: acct, error: acctErr } = await supabaseUser
      .from("antigravity_accounts")
      .select("*")
      .eq("id", body.account_id)
      .eq("workspace_profile_id", profile.id)
      .single();
    if (acctErr || !acct) return errorResponse("Antigravity account not found", 404);

    const { data: cred } = await supabaseAdmin
      .from("account_credentials")
      .select("encrypted_payload")
      .eq("account_type", "antigravity")
      .eq("account_id", acct.id)
      .single();
    if (!cred) {
      const { data: updated } = await supabaseAdmin
        .from("antigravity_accounts")
        .update({ auth_status: "disconnected", last_error: "No stored credential." })
        .eq("id", acct.id)
        .select()
        .single();
      return jsonResponse({ account: updated, valid: false });
    }

    const decrypted = await decryptSecretJson(String(cred.encrypted_payload));
    const verification = await verifyAntigravityCredential(String(acct.auth_mode), String(decrypted.secret ?? ""));
    const nextStatus = verification.valid ? "connected" : "expired";
    const { data: updated } = await supabaseAdmin
      .from("antigravity_accounts")
      .update({
        auth_status: nextStatus,
        last_validated_at: new Date().toISOString(),
        last_error: verification.error ?? null,
      })
      .eq("id", acct.id)
      .select()
      .single();

    return jsonResponse({ account: updated, valid: verification.valid });
  }

  if (body.action === "disconnect_antigravity") {
    if (!body.account_id) return errorResponse("account_id is required", 400);
    await supabaseAdmin
      .from("account_credentials")
      .delete()
      .eq("account_type", "antigravity")
      .eq("account_id", body.account_id)
      .eq("user_id", userId);

    const { data: updated, error: updErr } = await supabaseAdmin
      .from("antigravity_accounts")
      .update({ auth_status: "disconnected", last_error: null })
      .eq("id", body.account_id)
      .eq("user_id", userId)
      .select()
      .single();
    if (updErr) return errorResponse(updErr.message, 400);

    await supabaseAdmin.from("audit_events").insert({
      user_id: userId,
      workspace_profile_id: profile.id,
      event_type: "antigravity_account.disconnected",
      resource_type: "antigravity_accounts",
      resource_id: body.account_id,
    });
    return jsonResponse({ account: updated });
  }

  if (body.action === "connect_github") {
    const token = (body.github_token ?? "").trim();
    const mode = body.connection_mode ?? "fine_grained_pat";
    if (!token) return errorResponse("github_token is required", 400);

    const ghCheck = await verifyGitHubToken(token);
    if (!ghCheck.valid || !ghCheck.login) {
      return errorResponse(ghCheck.error ?? "GitHub token verification failed", 400);
    }

    const encrypted = await encryptSecretJson({ token, mode });
    let connRow: Record<string, unknown> | null = null;

    if (body.account_id) {
      const { data: updated, error: uErr } = await supabaseAdmin
        .from("github_connections")
        .update({
          connection_mode: mode,
          github_account_login: ghCheck.login,
          github_account_id: ghCheck.accountId ?? null,
          github_installation_id: body.github_installation_id ?? null,
          avatar_url: ghCheck.avatarUrl ?? null,
          auth_status: "connected",
          scopes: ghCheck.scopes ?? [],
          last_validated_at: new Date().toISOString(),
          last_error: null,
        })
        .eq("id", body.account_id)
        .eq("user_id", userId)
        .eq("workspace_profile_id", profile.id)
        .select()
        .single();
      if (uErr) return errorResponse(uErr.message, 400);
      connRow = updated;
    } else {
      const { data: created, error: cErr } = await supabaseAdmin
        .from("github_connections")
        .insert({
          user_id: userId,
          workspace_profile_id: profile.id,
          connection_mode: mode,
          github_account_login: ghCheck.login,
          github_account_id: ghCheck.accountId ?? null,
          github_installation_id: body.github_installation_id ?? null,
          avatar_url: ghCheck.avatarUrl ?? null,
          auth_status: "connected",
          scopes: ghCheck.scopes ?? [],
          last_validated_at: new Date().toISOString(),
        })
        .select()
        .single();
      if (cErr) return errorResponse(cErr.message, 400);
      connRow = created;
    }

    const connId = String(connRow!.id);
    const { error: vaultErr } = await supabaseAdmin
      .from("account_credentials")
      .upsert(
        {
          user_id: userId,
          workspace_profile_id: profile.id,
          account_type: "github",
          account_id: connId,
          encrypted_payload: encrypted,
          key_version: 1,
        },
        { onConflict: "account_type,account_id" },
      );
    if (vaultErr) return errorResponse(vaultErr.message, 500);

    if (!profile.default_github_connection_id) {
      await supabaseAdmin
        .from("workspace_profiles")
        .update({ default_github_connection_id: connId })
        .eq("id", profile.id);
    }

    await supabaseAdmin.from("audit_events").insert({
      user_id: userId,
      workspace_profile_id: profile.id,
      event_type: "github_connection.connected",
      resource_type: "github_connections",
      resource_id: connId,
      metadata: { login: ghCheck.login, mode },
    });

    return jsonResponse({ connection: connRow });
  }

  if (body.action === "disconnect_github") {
    if (!body.account_id) return errorResponse("account_id is required", 400);
    await supabaseAdmin
      .from("account_credentials")
      .delete()
      .eq("account_type", "github")
      .eq("account_id", body.account_id)
      .eq("user_id", userId);

    const { data: updated, error: updErr } = await supabaseAdmin
      .from("github_connections")
      .update({ auth_status: "disconnected", last_error: null })
      .eq("id", body.account_id)
      .eq("user_id", userId)
      .select()
      .single();
    if (updErr) return errorResponse(updErr.message, 400);

    await supabaseAdmin.from("audit_events").insert({
      user_id: userId,
      workspace_profile_id: profile.id,
      event_type: "github_connection.disconnected",
      resource_type: "github_connections",
      resource_id: body.account_id,
    });
    return jsonResponse({ connection: updated });
  }

  return errorResponse("Unsupported action", 400);
});
