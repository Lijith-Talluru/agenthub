# AgentHub — Google Antigravity Primary Engine Architecture

## Architecture Diagram

```
+---------------------------+     HTTPS + JWT      +-------------------------------+
|     AgentHub iOS App      | <------------------> |           Supabase            |
|  Default: AntigravitySDK  |  Tasks, Logs, Usage  | Auth, Postgres + RLS, Realtime|
|  Secondary: Gemini API    |                      | Edge Functions (dispatch/sync)|
+---------------------------+                      +---------------+---------------+
                                                                   |
                                                     workflow_dispatch
                                                                   v
+----------------------------------------------------------------------------------+
|             GitHub Actions Cloud Worker (`ubuntu-latest`, headless)              |
|                                                                                  |
|  1. Fetch Task & History (SUPABASE_SERVICE_ROLE_KEY / SUPABASE_SECRET_KEY)       |
|  2. Clone Repo & Branch (GitHub App or GITHUB_REPO_TOKEN / AGENTHUB_TOKEN)       |
|  3. Primary Engine: `AntigravitySDKProvider`                                     |
|       -> `antigravity_sdk_runner.py` (`pip install google-antigravity`)          |
|       -> `Agent(LocalAgentConfig(..., capabilities=CapabilitiesConfig()))`       |
|  4. Explicit-Only Fallback (`auto_fallback_enabled == true`): `GeminiProvider`   |
|       -> Gemini API (`generativelanguage.googleapis.com`) or                     |
|          Vertex Express (`aiplatform.googleapis.com` for `AQ.` keys)             |
|  5. Install Deps -> Lint/Test/Build -> 1 Auto-Repair Pass -> Commit & Push Branch|
|  6. Deploy Isolated Preview (Vercel Preview API) -> Emit `worker-callback`       |
+----------------------------------------------------------------------------------+
```

## Official Antigravity Headless Execution & Authentication

- **Verified SDK:** `google-antigravity` Python SDK (`pip install google-antigravity`, repository `google-antigravity/antigravity-sdk-python`), which bundles the compiled `localharness` agent runtime binary for headless Linux containers (`ubuntu-latest`) without requiring a desktop Antigravity IDE.
- **Headless Authentication:**
  - Server-side `ANTIGRAVITY_API_KEY` or `GEMINI_API_KEY` via `LocalAgentConfig(api_key=...)` (with `vertex=True` automatically enabled for `AQ.` Vertex AI Express keys), or Google Cloud ADC.
  - Consumer Google OAuth (`oauth-personal`) is **not** relayed through multi-tenant cloud backends, respecting Section 6 of the Antigravity Terms of Service.
- **Strict Engine Separation:**
  - `AntigravitySDKProvider` executes the `google-antigravity` Python SDK (`antigravity_sdk_runner.py`) — it **never** fakes Antigravity using plain Gemini REST completions.
  - `GeminiProvider` remains a separate secondary provider for manual selection or explicit opt-in fallback (`auto_fallback_enabled = true`).
  - `FutureManagedAntigravityProvider` remains isolated for future managed remote-agent APIs.
