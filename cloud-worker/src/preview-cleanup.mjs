import { deleteVercelPreviewDeployment } from "./vercel-preview.mjs";

/**
 * Deletes expired cloud preview deployments according to retention policy (`expires_at < now`).
 */
export async function cleanupExpiredPreviews({
  supabaseUrl = process.env.SUPABASE_URL,
  serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY,
  vercelToken = process.env.VERCEL_TOKEN,
  fetchImpl = fetch,
  deleteDeploymentFn = deleteVercelPreviewDeployment,
} = {}) {
  if (!supabaseUrl || !serviceRoleKey) {
    throw new Error("SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are required for cleanup.");
  }

  const nowIso = new Date().toISOString();
  const queryUrl = `${supabaseUrl}/rest/v1/task_previews?cleaned_up_at=is.null&deployment_id=not.is.null&expires_at=lt.${encodeURIComponent(nowIso)}&select=id,deployment_id,provider`;

  const resp = await fetchImpl(queryUrl, {
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
    },
  });

  if (!resp.ok) {
    throw new Error(`Failed to query expired previews (${resp.status}): ${await resp.text()}`);
  }

  const expired = await resp.json();
  let cleanedCount = 0;

  for (const row of expired) {
    let deleted = true;
    if (row.provider === "vercel" && row.deployment_id) {
      deleted = await deleteDeploymentFn({
        deploymentId: row.deployment_id,
        vercelToken,
        fetchImpl,
      });
    }

    if (deleted) {
      const patchResp = await fetchImpl(
        `${supabaseUrl}/rest/v1/task_previews?id=eq.${encodeURIComponent(row.id)}`,
        {
          method: "PATCH",
          headers: {
            apikey: serviceRoleKey,
            Authorization: `Bearer ${serviceRoleKey}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({ cleaned_up_at: new Date().toISOString() }),
        },
      );
      if (patchResp.ok) cleanedCount += 1;
    }
  }

  return { inspected: expired.length, cleaned: cleanedCount };
}

if (import.meta.url === `file://${process.argv[1]}`) {
  cleanupExpiredPreviews()
    .then((res) => console.log(JSON.stringify(res)))
    .catch((err) => {
      console.error(err);
      process.exit(1);
    });
}
