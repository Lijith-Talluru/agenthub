# Phase 2 — Supabase & GitHub App Setup Guide

This guide covers deploying the Phase 2 backend created in `supabase/`:

## 1. Apply the Postgres Schema & RLS Migration

Install the Supabase CLI (`brew install supabase/tap/supabase` on Mac), link your project, and push the migration:

```bash
supabase login
supabase link --project-ref <YOUR_PROJECT_REF>
supabase db push
```

Run database security & performance advisors after pushing:

```bash
supabase db advisors --linked
```

## 2. Configure Edge Function Secrets (Server-Side Only)

Never place these secrets in the iOS app. Set them only in Supabase Edge Function secrets:

```bash
supabase secrets set \
  GITHUB_APP_ID="<your_github_app_id>" \
  GITHUB_APP_PRIVATE_KEY="$(cat path/to/github-app.private-key.pem)" \
  GITHUB_WEBHOOK_SECRET="<your_github_webhook_secret>" \
  AGENTHUB_WORKER_CALLBACK_SECRET="<random_32byte_hex_secret>" \
  AGENTHUB_WORKER_REPO="<owner/agenthub-cloud-worker>" \
  AGENTHUB_WORKER_WORKFLOW="agenthub-worker.yml" \
  GITHUB_WORKER_DISPATCH_TOKEN="<fine_grained_pat_actions_write>"
```

## 3. Deploy Edge Functions

`supabase/config.toml` already disables gateway JWT checks on HMAC-verified webhooks (`worker-callback`, `github-webhook`) and enforces JWT verification on user endpoints (`dispatch-task`, `github-sync`).

```bash
supabase functions deploy dispatch-task
supabase functions deploy github-sync
supabase functions deploy worker-callback --no-verify-jwt
supabase functions deploy github-webhook --no-verify-jwt
```

## 4. Connect from the AgentHub iOS App

1. Open **Settings → Profile / Configuration** in AgentHub.
2. Enter your public Supabase Project URL (`https://<ref>.supabase.co`) and Publishable / Anon key.
3. Sign up or sign in with your user account.
4. Go to **Settings → Connected Accounts → Sync GitHub Repositories** to invoke `github-sync`.
