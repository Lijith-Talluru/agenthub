import type { SupabaseClient } from "npm:@supabase/supabase-js@2.49.4";

export interface ApnsEventInput {
  userId: string;
  category: "TASK_APPROVAL" | "AGENT_COMPLETED" | "AGENT_FAILED" | "AGENT_NEEDS_INPUT" | "AGENT_PROGRESS";
  title: string;
  subtitle: string;
  body: string;
  taskId: string;
  localWorkspaceId?: string | null;
  windowId?: string | null;
  permissionRequestId?: string | null;
  acpSessionId?: string | null;
  deepLink: string;
}

export interface ApnsDeliveryResult {
  configured: boolean;
  sent: number;
  failed: number;
  reason?: string;
}

function base64UrlEncode(data: Uint8Array | string): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : data;
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function pemToDerBytes(pem: string): Uint8Array {
  const clean = pem
    .replace(/\\n/g, "\n")
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const bin = atob(clean);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function derEcdsaToJose(sigBytes: Uint8Array): Uint8Array {
  // Web Crypto ES256 typically yields 64-byte IEEE P1363 (r || s); convert if DER-encoded.
  if (sigBytes.length === 64) return sigBytes;
  if (sigBytes[0] !== 0x30) return sigBytes;
  let offset = 2;
  if (sigBytes[1] & 0x80) {
    offset = 2 + (sigBytes[1] & 0x7f);
  }
  const readInt = () => {
    const len = sigBytes[offset + 1];
    const start = offset + 2;
    const raw = sigBytes.slice(start, start + len);
    offset = start + len;
    if (raw.length > 32) return raw.slice(raw.length - 32);
    if (raw.length < 32) {
      const padded = new Uint8Array(32);
      padded.set(raw, 32 - raw.length);
      return padded;
    }
    return raw;
  };
  const r = readInt();
  const s = readInt();
  const out = new Uint8Array(64);
  out.set(r, 0);
  out.set(s, 32);
  return out;
}

let cachedJwt: { token: string; issuedAtSec: number } | null = null;

async function signApnsJwt(keyId: string, teamId: string, privateKeyPem: string): Promise<string> {
  const nowSec = Math.floor(Date.now() / 1000);
  if (cachedJwt && nowSec - cachedJwt.issuedAtSec < 2700) {
    return cachedJwt.token;
  }

  const header = base64UrlEncode(JSON.stringify({ alg: "ES256", kid: keyId }));
  const claims = base64UrlEncode(JSON.stringify({ iss: teamId, iat: nowSec }));
  const signingInput = `${header}.${claims}`;

  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDerBytes(privateKeyPem),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );

  const rawSig = new Uint8Array(
    await crypto.subtle.sign(
      { name: "ECDSA", hash: "SHA-256" },
      key,
      new TextEncoder().encode(signingInput),
    ),
  );
  const jwt = `${signingInput}.${base64UrlEncode(derEcdsaToJose(rawSig))}`;
  cachedJwt = { token: jwt, issuedAtSec: nowSec };
  return jwt;
}

function isWithinQuietHours(prefs: Record<string, unknown> | null): boolean {
  if (!prefs || prefs.quiet_hours_enabled !== true) return false;
  const start = Number(prefs.quiet_hours_start_hour ?? 22);
  const end = Number(prefs.quiet_hours_end_hour ?? 7);
  const hour = new Date().getUTCHours();
  if (start === end) return false;
  if (start < end) return hour >= start && hour < end;
  return hour >= start || hour < end;
}

function allowsCategory(prefs: Record<string, unknown> | null, category: ApnsEventInput["category"]): boolean {
  if (!prefs) return true;
  switch (category) {
    case "TASK_APPROVAL":
      return prefs.approval_alerts !== false;
    case "AGENT_COMPLETED":
      return prefs.task_completion_alerts !== false;
    case "AGENT_FAILED":
      return prefs.agent_failure_alerts !== false;
    case "AGENT_PROGRESS":
      return prefs.agent_progress_alerts === true;
    default:
      return true;
  }
}

export async function sendApnsPushForEvent(
  supabaseAdmin: SupabaseClient,
  event: ApnsEventInput,
): Promise<ApnsDeliveryResult> {
  const keyId = (Deno.env.get("APNS_KEY_ID") ?? "").trim();
  const teamId = (Deno.env.get("APNS_TEAM_ID") ?? "").trim();
  const keyPem = (Deno.env.get("APNS_AUTH_KEY_P8") ?? "").trim();
  const bundleId = (Deno.env.get("APNS_BUNDLE_ID") ?? "com.lijithtalluru.agenthub").trim();

  if (!keyId || !teamId || !keyPem) {
    return { configured: false, sent: 0, failed: 0, reason: "APNS_NOT_CONFIGURED" };
  }

  const { data: prefs } = await supabaseAdmin
    .from("notification_preferences")
    .select("*")
    .eq("user_id", event.userId)
    .maybeSingle();

  if (!allowsCategory(prefs, event.category)) {
    return { configured: true, sent: 0, failed: 0, reason: "DISABLED_BY_PREFERENCE" };
  }
  if (isWithinQuietHours(prefs) && event.category !== "TASK_APPROVAL" && event.category !== "AGENT_FAILED") {
    return { configured: true, sent: 0, failed: 0, reason: "QUIET_HOURS" };
  }

  const { data: tokens } = await supabaseAdmin
    .from("device_tokens")
    .select("id, device_token, environment")
    .eq("user_id", event.userId)
    .eq("platform", "ios")
    .eq("is_active", true);

  if (!tokens || tokens.length === 0) {
    return { configured: true, sent: 0, failed: 0, reason: "NO_ACTIVE_DEVICE_TOKENS" };
  }

  let jwt: string;
  try {
    jwt = await signApnsJwt(keyId, teamId, keyPem);
  } catch (err) {
    return {
      configured: true,
      sent: 0,
      failed: tokens.length,
      reason: `APNS_JWT_SIGN_FAILED: ${err instanceof Error ? err.message : String(err)}`,
    };
  }

  const apnsPayload = JSON.stringify({
    aps: {
      alert: {
        title: event.title.slice(0, 120),
        subtitle: event.subtitle.slice(0, 120),
        body: event.body.slice(0, 200),
      },
      sound: prefs?.play_sounds === false ? undefined : "default",
      category: event.category,
      "thread-id": event.windowId || event.taskId,
      "interruption-level": event.category === "TASK_APPROVAL" || event.category === "AGENT_FAILED" ? "time-sensitive" : "active",
    },
    task_id: event.taskId,
    local_workspace_id: event.localWorkspaceId ?? null,
    window_id: event.windowId ?? null,
    permission_request_id: event.permissionRequestId ?? null,
    acp_session_id: event.acpSessionId ?? null,
    deep_link: event.deepLink,
  });

  let sent = 0;
  let failed = 0;

  for (const row of tokens) {
    const host = row.environment === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
    try {
      const resp = await fetch(`https://${host}/3/device/${row.device_token}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${jwt}`,
          "apns-topic": bundleId,
          "apns-push-type": "alert",
          "apns-priority": event.category === "AGENT_PROGRESS" ? "5" : "10",
          "content-type": "application/json",
        },
        body: apnsPayload,
      });
      if (resp.ok) {
        sent += 1;
      } else {
        failed += 1;
        const errBody = await resp.text().catch(() => "");
        if (resp.status === 410 || errBody.includes("BadDeviceToken") || errBody.includes("Unregistered")) {
          await supabaseAdmin.from("device_tokens").update({ is_active: false }).eq("id", row.id);
        }
      }
    } catch {
      failed += 1;
    }
  }

  return { configured: true, sent, failed };
}
