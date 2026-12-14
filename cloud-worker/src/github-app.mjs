import crypto from "node:crypto";

function base64Url(input) {
  return Buffer.from(input)
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

export function createGitHubAppJwt(appId, privateKeyPem) {
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const payload = base64Url(JSON.stringify({ iat: now - 60, exp: now + 540, iss: String(appId) }));
  const signingInput = `${header}.${payload}`;
  const signature = crypto.createSign("RSA-SHA256").update(signingInput).sign(privateKeyPem);
  return `${signingInput}.${base64Url(signature)}`;
}

export async function mintGitHubInstallationToken({
  installationId,
  appId = process.env.GITHUB_APP_ID,
  privateKeyPem = process.env.GITHUB_APP_PRIVATE_KEY,
  fetchImpl = fetch,
}) {
  if (!appId || !privateKeyPem || !installationId) {
    throw new Error("GitHub App credentials or installationId missing.");
  }
  const jwt = createGitHubAppJwt(appId, privateKeyPem);
  const resp = await fetchImpl(
    `https://api.github.com/app/installations/${installationId}/access_tokens`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${jwt}`,
        Accept: "application/vnd.github+json",
        "User-Agent": "AgentHub-Cloud-Worker",
      },
    },
  );
  if (!resp.ok) {
    throw new Error(`GitHub installation token failed (${resp.status}): ${await resp.text()}`);
  }
  const data = await resp.json();
  return data.token;
}

/**
 * Opens a Pull Request targeting baseBranch. Never merges into main automatically.
 */
export async function createGitHubPullRequest({
  owner,
  repo,
  head,
  base,
  title,
  body,
  token,
  fetchImpl = fetch,
}) {
  const resp = await fetchImpl(`https://api.github.com/repos/${owner}/${repo}/pulls`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: "application/vnd.github+json",
      "Content-Type": "application/json",
      "User-Agent": "AgentHub-Cloud-Worker",
    },
    body: JSON.stringify({ title, head, base, body }),
  });

  if (!resp.ok) {
    throw new Error(`GitHub PR creation failed (${resp.status}): ${await resp.text()}`);
  }
  const data = await resp.json();
  return {
    number: data.number,
    html_url: data.html_url,
  };
}
