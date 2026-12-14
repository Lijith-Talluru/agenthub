import crypto from "node:crypto";
import path from "node:path";

const SECRET_PATTERNS = [
  /ghp_[A-Za-z0-9]{10,}/g,
  /ghs_[A-Za-z0-9]{10,}/g,
  /github_pat_[A-Za-z0-9_]{15,}/g,
  /vcp_[A-Za-z0-9_]{12,}/g,
  /AQ\.[A-Za-z0-9._\-]{16,}/g,
  /AIza[0-9A-Za-z\-_]{20,}/g,
  /sk-[A-Za-z0-9\-_]{12,}/g,
  /x-access-token:[^@\s]+@/gi,
  /Bearer\s+[A-Za-z0-9\-_.]{16,}/gi,
];

/**
 * Redacts credentials, OAuth tokens, and API keys before logs leave the worker.
 */
export function redactSecrets(input, explicitSecrets = []) {
  let output = String(input ?? "");
  for (const secret of explicitSecrets) {
    if (secret && secret.length >= 6) {
      output = output.split(secret).join("[REDACTED]");
    }
  }
  for (const pattern of SECRET_PATTERNS) {
    output = output.replace(pattern, "[REDACTED]");
  }
  return output;
}

/**
 * Signs a JSON payload using HMAC-SHA256 matching worker-callback Edge Function verification.
 */
export function signCallbackPayload(secret, rawBody) {
  const hex = crypto.createHmac("sha256", secret).update(rawBody).digest("hex");
  return `sha256=${hex}`;
}

/**
 * Ensures any AI-requested file modification resolves strictly inside the isolated workspace root.
 */
export function resolveInsideWorkspace(workspaceRoot, relativePath) {
  if (!relativePath || path.isAbsolute(relativePath)) {
    throw new Error(`Unsafe file path rejected: ${relativePath}`);
  }
  const normalizedRoot = path.resolve(workspaceRoot);
  const resolved = path.resolve(normalizedRoot, relativePath);
  if (resolved !== normalizedRoot && !resolved.startsWith(normalizedRoot + path.sep)) {
    throw new Error(`Path traversal rejected: ${relativePath}`);
  }
  if (resolved.split(path.sep).includes(".git")) {
    throw new Error(`Refusing to modify .git internals: ${relativePath}`);
  }
  return resolved;
}

/**
 * Rejects localhost and non-HTTPS preview URLs before reporting to Supabase.
 */
export function isValidCloudPreviewUrl(rawUrl) {
  if (!rawUrl) return false;
  try {
    const parsed = new URL(rawUrl);
    if (parsed.protocol !== "https:") return false;
    const host = parsed.hostname.toLowerCase();
    if (!host) return false;
    if (["localhost", "127.0.0.1", "0.0.0.0", "::1", "[::1]"].includes(host)) {
      return false;
    }
    if (host.endsWith(".local")) return false;
    return true;
  } catch {
    return false;
  }
}
