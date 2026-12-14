import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { decryptSecretJson } from "../_shared/crypto-vault.ts";
import { mintInstallationAccessToken } from "../_shared/github-app.ts";

interface FilesRequest {
  repository_id: string;
  action: "tree" | "file" | "branches";
  branch?: string;
  path?: string;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return errorResponse("Method not allowed", 405);
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return errorResponse("Missing Authorization header", 401);

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    { global: { headers: { Authorization: authHeader } } },
  );

  const { data: userData, error: authError } = await supabase.auth.getUser();
  if (authError || !userData.user) return errorResponse("Unauthorized", 401);

  let body: FilesRequest;
  try {
    body = await req.json();
  } catch {
    return errorResponse("Invalid JSON", 400);
  }

  if (!body.repository_id || !body.action) {
    return errorResponse("repository_id and action are required", 400);
  }

  const { data: repo, error: repoErr } = await supabase
    .from("repositories")
    .select("*")
    .eq("id", body.repository_id)
    .single();

  if (repoErr || !repo) {
    return errorResponse("Repository not found or access denied", 404);
  }

  let githubToken = "";

  if (repo.github_connection_id) {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? Deno.env.get("SUPABASE_SECRET_KEY") ?? "";
    const supabaseAdmin = createClient(supabaseUrl, serviceKey);
    const { data: cred } = await supabaseAdmin
      .from("account_credentials")
      .select("encrypted_payload")
      .eq("account_type", "github")
      .eq("account_id", repo.github_connection_id)
      .maybeSingle();
    if (cred) {
      const decrypted = await decryptSecretJson(String(cred.encrypted_payload));
      githubToken = String(decrypted.token ?? "");
    }
  }

  const appId = Deno.env.get("GITHUB_APP_ID");
  const privateKeyPem = Deno.env.get("GITHUB_APP_PRIVATE_KEY");
  if (!githubToken && appId && privateKeyPem && repo.installation_id) {
    const { data: inst } = await supabase
      .from("github_installations")
      .select("github_installation_id")
      .eq("id", repo.installation_id)
      .single();
    if (inst?.github_installation_id) {
      githubToken = await mintInstallationAccessToken(Number(inst.github_installation_id), appId, privateKeyPem);
    }
  }

  if (!githubToken && !repo.workspace_profile_id) {
    githubToken =
      Deno.env.get("GITHUB_REPO_TOKEN") ??
      Deno.env.get("GITHUB_WORKER_DISPATCH_TOKEN") ??
      Deno.env.get("AGENTHUB_TOKEN") ??
      "";
  }

  if (!githubToken) {
    return errorResponse("Server GitHub credentials are not configured.", 503);
  }

  const branch = body.branch || repo.default_branch || "main";
  const headers = {
    Authorization: `Bearer ${githubToken}`,
    Accept: "application/vnd.github+json",
    "User-Agent": "AgentHub-File-Explorer",
  };

  if (body.action === "branches") {
    const resp = await fetch(
      `https://api.github.com/repos/${repo.owner}/${repo.name}/branches?per_page=100`,
      { headers },
    );
    if (!resp.ok) return errorResponse(`GitHub branches error (${resp.status})`, 502);
    const rawBranches = await resp.json();
    const branches = (Array.isArray(rawBranches) ? rawBranches : []).map((b: Record<string, unknown>) => ({
      name: String(b.name),
      sha: String(((b.commit ?? {}) as Record<string, unknown>).sha ?? "").slice(0, 7),
      protected: Boolean(b.protected ?? false),
    }));
    return jsonResponse({ branches });
  }

  if (body.action === "tree") {
    const resp = await fetch(
      `https://api.github.com/repos/${repo.owner}/${repo.name}/git/trees/${encodeURIComponent(branch)}?recursive=1`,
      { headers },
    );
    if (!resp.ok) return errorResponse(`GitHub tree error (${resp.status})`, 502);
    const data = await resp.json();
    const entries = ((data.tree ?? []) as Array<Record<string, unknown>>)
      .filter((item) => !String(item.path ?? "").startsWith(".git/"))
      .slice(0, 800)
      .map((item) => ({
        path: String(item.path ?? ""),
        type: String(item.type ?? "blob"),
        size: typeof item.size === "number" ? item.size : 0,
      }));
    return jsonResponse({ branch, entries, truncated: Boolean(data.truncated) });
  }

  if (body.action === "file") {
    const filePath = (body.path ?? "").replace(/^\/+/, "");
    if (!filePath || filePath.includes("..")) {
      return errorResponse("Invalid file path", 400);
    }
    const resp = await fetch(
      `https://api.github.com/repos/${repo.owner}/${repo.name}/contents/${filePath.split("/").map(encodeURIComponent).join("/")}?ref=${encodeURIComponent(branch)}`,
      { headers },
    );
    if (!resp.ok) return errorResponse(`GitHub file error (${resp.status})`, resp.status === 404 ? 404 : 502);
    const data = await resp.json();
    const size = Number(data.size ?? 0);
    if (size > 262_144) {
      return errorResponse("File exceeds 256 KB mobile preview limit.", 413);
    }
    const base64Content = String(data.content ?? "").replace(/\s+/g, "");
    const decoded = new TextDecoder().decode(Uint8Array.from(atob(base64Content), (c) => c.charCodeAt(0)));
    return jsonResponse({ path: filePath, branch, size, content: decoded });
  }

  return errorResponse("Unsupported action", 400);
});
