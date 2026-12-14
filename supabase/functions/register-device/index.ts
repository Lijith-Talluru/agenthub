import { createClient } from "npm:@supabase/supabase-js@2.49.4";
import { corsHeaders, errorResponse, jsonResponse } from "../_shared/cors.ts";

interface RegisterDevicePayload {
  device_token?: string;
  environment?: "sandbox" | "production";
  preferences?: Record<string, unknown>;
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

  let body: RegisterDevicePayload;
  try {
    body = await req.json();
  } catch {
    return errorResponse("Invalid JSON", 400);
  }

  if (body.device_token) {
    const cleanToken = body.device_token.trim();
    if (cleanToken.length < 16 || cleanToken.length > 256) {
      return errorResponse("Invalid APNs device token length", 400);
    }
    const { error: tokenErr } = await supabase.from("device_tokens").upsert(
      {
        user_id: userData.user.id,
        device_token: cleanToken,
        platform: "ios",
        environment: body.environment === "sandbox" ? "sandbox" : "production",
        is_active: true,
      },
      { onConflict: "user_id,device_token" },
    );
    if (tokenErr) return errorResponse(tokenErr.message, 400);
  }

  if (body.preferences && typeof body.preferences === "object") {
    const { error: prefErr } = await supabase.from("notification_preferences").upsert(
      {
        user_id: userData.user.id,
        ...body.preferences,
      },
      { onConflict: "user_id" },
    );
    if (prefErr) return errorResponse(prefErr.message, 400);
  }

  return jsonResponse({ ok: true });
});
