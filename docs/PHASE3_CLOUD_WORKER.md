# Phase 3 — Cloud Coding Worker & Provider Runtime

The `cloud-worker/` package executes remote coding tasks asynchronously on GitHub Actions (`ubuntu-latest`) or any isolated container runner—never on the user's laptop and never inside Supabase Edge Functions.

## Provider Abstraction (`cloud-worker/src/providers/`)

1. **`GeminiProvider`** (`gemini-provider.mjs`):
   - Calls Google Gemini `generateContent` API using server-side `GEMINI_API_KEY`.
   - Receives repository file list, project instruction files (`AGENTS.md`, `CLAUDE.md`, `.github/copilot-instructions.md`, `README.md`), and full conversation history.
2. **`AntigravitySDKProvider`** (`antigravity-sdk-provider.mjs`):
   - Integrates with the Antigravity SDK runtime (`ANTIGRAVITY_SDK_ENDPOINT` or `ANTIGRAVITY_SDK_COMMAND`) inside the isolated worker container.
   - `isManagedRemoteAgentsAPI === false` — strictly an SDK adapter, never presented as Google's managed Remote Agents API.
3. **`FutureManagedAntigravityProvider`** (`future-managed-provider.mjs`):
   - Reserved adapter (`isManagedRemoteAgentsAPI === true`) kept decoupled from `AntigravitySDKProvider`.

## Required GitHub Actions Secrets

Configure these secrets in your worker repository (`Settings → Secrets and variables → Actions`):

- `SUPABASE_URL`
- `SUPABASE_SERVICE_ROLE_KEY`
- `AGENTHUB_WORKER_CALLBACK_SECRET` (must match Supabase Edge Function secret)
- `GITHUB_APP_ID`
- `GITHUB_APP_PRIVATE_KEY`
- `GEMINI_API_KEY` (for `GeminiProvider`)
- `ANTIGRAVITY_SDK_ENDPOINT` / `ANTIGRAVITY_SDK_COMMAND` / `ANTIGRAVITY_SDK_API_KEY` (optional, for `AntigravitySDKProvider`)

## Local Verification

```bash
cd cloud-worker
npm test
```
