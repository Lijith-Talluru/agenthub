# AgentHub — End-to-End Production Deployment Checklist

Use this checklist to take AgentHub live across iOS, Supabase, GitHub App, GitHub Actions, and Vercel Previews.

## 1. Supabase Project Setup
1. Create a Supabase project and note its public **Project URL** and **Publishable / Anon Key**.
2. Push migrations:
   ```bash
   supabase link --project-ref <YOUR_PROJECT_REF>
   supabase db push
   supabase db advisors --linked
   ```
3. Verify RLS is enabled and forced on all 9 tables (`profiles`, `github_installations`, `repositories`, `tasks`, `task_messages`, `task_logs`, `task_code_changes`, `task_test_runs`, `task_previews`).
4. Set Edge Function secrets (never placed in iOS):
   - `GITHUB_APP_ID`
   - `GITHUB_APP_PRIVATE_KEY`
   - `GITHUB_WEBHOOK_SECRET`
   - `AGENTHUB_WORKER_CALLBACK_SECRET`
   - `AGENTHUB_WORKER_REPO`
   - `AGENTHUB_WORKER_WORKFLOW=agenthub-worker.yml`
   - `GITHUB_WORKER_DISPATCH_TOKEN`
5. Deploy Edge Functions:
   ```bash
   supabase functions deploy dispatch-task
   supabase functions deploy github-sync
   supabase functions deploy worker-callback --no-verify-jwt
   supabase functions deploy github-webhook --no-verify-jwt
   ```

## 2. GitHub App Setup (Least Privilege)
1. Create a GitHub App with repository permissions:
   - **Contents**: Read & Write (for feature branch cloning & pushing)
   - **Pull requests**: Read & Write (for creating PRs)
   - **Metadata**: Read-only
2. Configure the Webhook URL to `https://<YOUR_PROJECT_REF>.supabase.co/functions/v1/github-webhook` with `GITHUB_WEBHOOK_SECRET`.
3. Install the GitHub App only on the repositories you want AgentHub to access.

## 3. Cloud Worker & Live Preview Hosting (GitHub Actions + Vercel)
In your repository hosting `.github/workflows/agenthub-worker.yml` and `.github/workflows/preview-cleanup.yml`, configure Actions Secrets:
- `SUPABASE_URL`
- `SUPABASE_SERVICE_ROLE_KEY`
- `AGENTHUB_WORKER_CALLBACK_SECRET`
- `GITHUB_APP_ID`
- `GITHUB_APP_PRIVATE_KEY`
- `GEMINI_API_KEY`
- `VERCEL_TOKEN` (and optional `VERCEL_ORG_ID`)
- Optional `ANTIGRAVITY_SDK_ENDPOINT` / `ANTIGRAVITY_SDK_COMMAND` / `ANTIGRAVITY_SDK_API_KEY`

## 4. iOS App Verification (Mac / Xcode)
1. Open `AgentHub.xcodeproj` in Xcode 15+.
2. Run unit tests (`Cmd + U`) to verify `AgentHubTests`.
3. Run on iPhone / Simulator (`Cmd + R`), open **Settings → Profile / Configuration**, enter your public Supabase URL & Publishable Key, sign in, and sync repositories under **Connected Accounts**.
4. Verify security boundaries:
   - No `service_role`, `GITHUB_APP_PRIVATE_KEY`, `GEMINI_API_KEY`, or `VERCEL_TOKEN` in the iOS bundle.
   - All preview URLs use `https://` and never `localhost`.
   - `main` branch merges always require explicit user approval.
