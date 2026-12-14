import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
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

  const { data: installations, error: instError } = await supabase
    .from("github_installations")
    .select("*")
    .eq("is_active", true);

  if (instError) {
    return errorResponse(instError.message, 400);
  }

  const appId = Deno.env.get("GITHUB_APP_ID");
  const privateKeyPem = Deno.env.get("GITHUB_APP_PRIVATE_KEY");
  const fallbackPat = Deno.env.get("GITHUB_REPO_TOKEN") ?? Deno.env.get("GITHUB_WORKER_DISPATCH_TOKEN");
  const syncedRepos: unknown[] = [];

  if (appId && privateKeyPem && (installations ?? []).length > 0) {
    for (const inst of installations ?? []) {
      const token = await mintInstallationAccessToken(
        Number(inst.github_installation_id),
        appId,
        privateKeyPem,
      );

      const ghResp = await fetch("https://api.github.com/installation/repositories?per_page=100", {
        headers: {
          Authorization: `Bearer ${token}`,
          Accept: "application/vnd.github+json",
          "User-Agent": "AgentHub-GitHub-Sync",
        },
      });

      if (!ghResp.ok) {
        const text = await ghResp.text();
        return errorResponse(`GitHub API error (${ghResp.status}): ${text}`, 502);
      }

      const payload = await ghResp.json();
      const rows = (payload.repositories ?? []).map((repo: Record<string, unknown>) => {
        const ownerObj = (repo.owner ?? {}) as Record<string, unknown>;
        return {
          user_id: userData.user!.id,
          installation_id: inst.id,
          github_repo_id: repo.id,
          owner: String(ownerObj.login ?? inst.account_login),
          name: String(repo.name),
          default_branch: String(repo.default_branch ?? "main"),
          framework: detectFramework(String(repo.name ?? ""), (repo.language as string | null) ?? null),
          is_private: Boolean(repo.private ?? true),
          last_synced_at: new Date().toISOString(),
        };
      });

      if (rows.length > 0) {
        const { data: upserted, error: upsertError } = await supabase
          .from("repositories")
          .upsert(rows, { onConflict: "user_id,github_repo_id" })
          .select();

        if (upsertError) {
          return errorResponse(upsertError.message, 400);
        }
        syncedRepos.push(...(upserted ?? []));
      }
    }
    return jsonResponse({ repositories: syncedRepos, count: syncedRepos.length });
  }

  if (!fallbackPat) {
    return errorResponse("Configure GitHub App credentials or GITHUB_REPO_TOKEN in Supabase Secrets.", 503);
  }

  const ghResp = await fetch("https://api.github.com/user/repos?per_page=100&sort=updated", {
    headers: {
      Authorization: `Bearer ${fallbackPat}`,
      Accept: "application/vnd.github+json",
      "User-Agent": "AgentHub-GitHub-Sync",
    },
  });

  if (!ghResp.ok) {
    const text = await ghResp.text();
    return errorResponse(`GitHub API error (${ghResp.status}): ${text}`, 502);
  }

  const reposPayload = await ghResp.json();
  const rows = (Array.isArray(reposPayload) ? reposPayload : []).map((repo: Record<string, unknown>) => {
    const ownerObj = (repo.owner ?? {}) as Record<string, unknown>;
    return {
      user_id: userData.user!.id,
      installation_id: null,
      github_repo_id: repo.id,
      owner: String(ownerObj.login ?? "owner"),
      name: String(repo.name),
      default_branch: String(repo.default_branch ?? "main"),
      framework: detectFramework(String(repo.name ?? ""), (repo.language as string | null) ?? null),
      is_private: Boolean(repo.private ?? true),
      last_synced_at: new Date().toISOString(),
    };
  });

  if (rows.length > 0) {
    const { data: upserted, error: upsertError } = await supabase
      .from("repositories")
      .upsert(rows, { onConflict: "user_id,github_repo_id" })
      .select();

    if (upsertError) {
      return errorResponse(upsertError.message, 400);
    }
    syncedRepos.push(...(upserted ?? []));
  }

  return jsonResponse({ repositories: syncedRepos, count: syncedRepos.length });
});
