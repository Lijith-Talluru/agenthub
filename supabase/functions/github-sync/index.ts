import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { decryptSecretJson } from "../_shared/crypto-vault.ts";
import { mintInstallationAccessToken } from "../_shared/github-app.ts";

function detectFramework(repoName: string, language: string | null): string {
  const lower = repoName.toLowerCase();
  if (lower.includes("vite")) return "Vite";
  if (lower.includes("astro")) return "Astro";
  if (lower.includes("react")) return "React";
  if (language === "Swift") return "Swift / iOS";
  return "Next.js";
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
  const supabase = createClient(supabaseUrl, supabaseKey, {
    global: { headers: { Authorization: authHeader } },
  });

  const { data: userData, error: authError } = await supabase.auth.getUser();
  if (authError || !userData.user) {
    return errorResponse("Unauthorized", 401);
  }

  let body: { workspace_profile_id?: string; github_connection_id?: string } = {};
  try {
    const text = await req.text();
    if (text.trim()) body = JSON.parse(text);
  } catch {
    return errorResponse("Invalid JSON body", 400);
  }

  // Per-profile GitHub connection sync (strict workspace_profile_id isolation)
  if (body.workspace_profile_id) {
    const { data: profile, error: profErr } = await supabase
      .from("workspace_profiles")
      .select("id, default_github_connection_id")
      .eq("id", body.workspace_profile_id)
      .single();
    if (profErr || !profile) {
      return errorResponse("Workspace profile not found or access denied", 404);
    }

    const connId = body.github_connection_id ?? profile.default_github_connection_id;
    let ghConnQuery = supabase
      .from("github_connections")
      .select("*")
      .eq("workspace_profile_id", profile.id)
      .eq("auth_status", "connected");
    if (connId) {
      ghConnQuery = ghConnQuery.eq("id", connId);
    }
    const { data: ghConnections } = await ghConnQuery.limit(1);
    const ghConn = ghConnections?.[0];
    if (!ghConn) {
      return errorResponse("Connect a GitHub account to this profile first.", 400);
    }

    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY") ?? "";
    const supabaseAdmin = createClient(supabaseUrl, serviceKey);
    const { data: cred } = await supabaseAdmin
      .from("account_credentials")
      .select("encrypted_payload")
      .eq("account_type", "github")
      .eq("account_id", ghConn.id)
      .maybeSingle();
    if (!cred) {
      return errorResponse("Stored GitHub token missing; reconnect GitHub in this profile.", 409);
    }
    const decrypted = await decryptSecretJson(String(cred.encrypted_payload));
    const pat = String(decrypted.token ?? "");
    if (!pat) {
      return errorResponse("Invalid stored GitHub credential.", 409);
    }

    const ghResp = await fetch(
      "https://api.github.com/user/repos?per_page=100&sort=updated&affiliation=owner,collaborator,organization_member",
      {
        headers: {
          Authorization: `Bearer ${pat}`,
          Accept: "application/vnd.github+json",
          "User-Agent": "AgentHub-GitHub-Sync",
        },
      },
    );
    if (!ghResp.ok) {
      if (ghResp.status === 401 || ghResp.status === 403) {
        await supabaseAdmin
          .from("github_connections")
          .update({ auth_status: "expired", last_error: `GitHub API returned ${ghResp.status}` })
          .eq("id", ghConn.id);
      }
      const errText = await ghResp.text();
      return errorResponse(`GitHub API error (${ghResp.status}): ${errText}`, 502);
    }

    const reposPayload = await ghResp.json();
    const rows = (Array.isArray(reposPayload) ? reposPayload : []).map((repo: Record<string, unknown>) => {
      const ownerObj = (repo.owner ?? {}) as Record<string, unknown>;
      return {
        user_id: userData.user!.id,
        workspace_profile_id: profile.id,
        github_connection_id: ghConn.id,
        installation_id: null,
        github_repo_id: repo.id,
        owner: String(ownerObj.login ?? ghConn.github_account_login),
        name: String(repo.name),
        default_branch: String(repo.default_branch ?? "main"),
        framework: detectFramework(String(repo.name ?? ""), (repo.language as string | null) ?? null),
        is_private: Boolean(repo.private ?? true),
        last_synced_at: new Date().toISOString(),
      };
    });

    if (rows.length > 0) {
      const { data: upserted, error: upsertError } = await supabaseAdmin
        .from("repositories")
        .upsert(rows, { onConflict: "workspace_profile_id,github_repo_id" })
        .select();
      if (upsertError) return errorResponse(upsertError.message, 400);
      return jsonResponse({ repositories: upserted ?? [], count: (upserted ?? []).length });
    }
    return jsonResponse({ repositories: [], count: 0 });
  }

  return errorResponse("workspace_profile_id is required to sync repositories into an isolated workspace.", 400);
});
