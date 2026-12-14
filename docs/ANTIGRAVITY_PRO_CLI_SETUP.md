# SparkFlow — Google AI Pro Subscription & Antigravity CLI (`agy`) Architecture

## 1. Overview & Terms Compliance

SparkFlow routes primary Antigravity tasks bound to `auth_mode = 'agy_cli_session'` through Google's official Antigravity CLI (`agy -p --output-format stream-json`) running on the user's persistent host or cloud VM.

Per **Google Antigravity Additional Terms of Service** (`https://antigravity.google/terms`):
- **Permitted:** Running the **unmodified Antigravity CLI in headless mode** (`agy -p`) and wrapping it with your own client interface, when operated by the entitled subscriber for their own use.
- **Prohibited:** Extracting, copying, or transferring OAuth tokens out of the Antigravity keyring for use in third-party runtimes, modifying/bypassing the Antigravity harness, or sharing/pooling one subscription across multiple users.

Therefore, SparkFlow **never extracts or uploads OAuth tokens** (`manage-accounts` explicitly rejects any secret uploaded under `agy_cli_session`). Authentication lives strictly inside the host OS keyring (`agy login` / `agy login --no-browser`).

## 2. Why a Persistent VM/Host is Required (Not Stateless GitHub Actions)

- Official Antigravity headless docs (`https://antigravity.google/docs/cli/headless.md`) state:
  > *"Headless mode uses your cached credentials. Authenticate once with an interactive `agy` session first. In a non-interactive environment with no terminal (for example, CI), a run that isn't already authenticated exits with an `authentication required` error instead of hanging."*
- Ephemeral GitHub Actions hosted runners wipe disk and OS keyrings after every job, so an interactive `agy login` session cannot persist across stateless runs without forbidden token extraction.
- **Persistent Worker Solution:** Run `cloud-worker/src/worker-server.mjs` on a persistent VM (e.g., Ubuntu 24.04 on GCE/Oracle/Hetzner or an always-on Mac/Linux host) with:
  1. Official `agy` installed via `curl -fsSL https://antigravity.google/cli/install.sh | bash`
  2. `dbus-user-session` + `gnome-keyring` + `loginctl enable-linger $USER`
  3. One-time interactive `agy login --no-browser`
  4. SparkFlow's persistent HTTP worker registering heartbeats into `cloud_workers` (`worker_kind: 'persistent_vm'`).

Once online, your laptop can be completely **switched OFF**, and iPhone prompts dispatch through `dispatch-task` -> `worker-server.mjs` -> `AntigravityCLIProvider` (`agy -p --output-format stream-json`).

## 3. Billing Isolation & Telemetry

- `AntigravityCLIProvider` (`cloud-worker/src/providers/antigravity-cli-provider.mjs`) strips `GEMINI_API_KEY`, `ANTIGRAVITY_API_KEY`, `GOOGLE_API_KEY`, `GOOGLE_APPLICATION_CREDENTIALS`, and `GOOGLE_GENAI_USE_VERTEXAI` from the `agy` child environment.
- No Vertex AI pay-as-you-go billing or Gemini Developer API keys are used.
- `run-worker.mjs` never silently falls back to `GeminiProvider` when `agy login --status` fails (`auth_expired = true`).
- Real NDJSON events (`init`, `step_update`, `result`) and `agy usage` remaining quota windows (Weekly / 5-Hour limits) are captured natively without fabrication.
- Follow-up prompts continue the same workspace conversation via `--conversation <antigravity_session_id>`.
