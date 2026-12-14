import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";
import { verifyHmacSha256 } from "../_shared/security.ts";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return errorResponse("Method not allowed", 405);
  }

  const webhookSecret = Deno.env.get("GITHUB_WEBHOOK_SECRET") ?? "";
  const rawBody = await req.text();
  const signature = req.headers.get("X-Hub-Signature-256");

  const valid = await verifyHmacSha256(webhookSecret, rawBody, signature);
  if (!valid) {
    return errorResponse("Invalid GitHub webhook signature", 401);
  }

  const event = req.headers.get("X-GitHub-Event") ?? "";
  const payload = JSON.parse(rawBody) as Record<string, unknown>;

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  );

  if (event === "installation") {
    const installation = (payload.installation ?? {}) as Record<string, unknown>;
    const installationId = Number(installation.id ?? 0);
    const action = String(payload.action ?? "");

    if (installationId && (action === "deleted" || action === "suspend")) {
      await supabase
        .from("github_installations")
        .update({ is_active: false })
        .eq("github_installation_id", installationId);
    } else if (installationId && action === "unsuspend") {
      await supabase
        .from("github_installations")
        .update({ is_active: true })
        .eq("github_installation_id", installationId);
    }
  }

  return jsonResponse({ received: true, event });
});
