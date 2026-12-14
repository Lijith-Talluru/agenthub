# AgentHub — Technical Implementation Plan

## Overview

AgentHub enables a user to control AI coding agents from an iOS app anywhere in the world without keeping a personal Windows or Mac laptop powered on.

This document defines the phased architecture across six core subsystems:
1. **Cloud Task Execution**
2. **Antigravity / Gemini Provider Integration**
3. **GitHub Repository Access**
4. **Preview Deployment**
5. **Iterative User Feedback**
6. **Approval and Pull Request Workflow**

> **Current Phase:** Phase 1 (iOS Application Foundation Only).  
> Cloud workers, Supabase backend schema, GitHub App webhooks, and live Vercel/preview runners are **not** implemented in Phase 1; iOS defines clean service protocols and realistic local mocks so every screen and state transition can be tested in Xcode.

---

## Architecture Diagram

```
+-----------------------+        HTTPS / Realtime         +-------------------------+
|   AgentHub iOS App    | <-----------------------------> |        Supabase         |
|  (SwiftUI + MVVM)     |   Auth, Tasks, Logs, Messages   | Auth, Postgres, RT, RLS |
+-----------------------+                                 +------------+------------+
                                                                       |
                                                        Webhook / Dispatch (Server-Side)
                                                                       v
+-----------------------------------------------------------------------------------+
|                    Cloud Execution Worker (GitHub Actions / Runner)               |
|  1. Fetch Task & Context  2. Clone Repo & Branch  3. Run Coding Provider          |
|  4. Install/Lint/Test     5. Build & Deploy Preview  6. Emit Logs & Diffs         |
+------+-------------------------------+------------------------------------+-------+
       |                               |                                    |
       v                               v                                    v
+--------------+             +-------------------+                +-----------------+
|    GitHub    |             |   AI Providers    |                | Preview Host    |
| App / Repo / |             | - GeminiProvider  |                | (Vercel / Ephem |
| Feature PR   |             | - AntigravitySDK  |                |  Cloud Preview) |
+--------------+             | - FutureManaged   |                +-----------------+
                             +-------------------+
```

---

## 1. Cloud Task Execution (Phase 2)

- **Why outside Supabase Edge Functions:** Edge Functions have short execution budgets and no full container toolchain (`git`, `node`, `npm`/`pnpm`, `pytest`, build tools). Long-running coding jobs must run in dedicated ephemeral cloud workers.
- **Worker Orchestration:**
  - iOS inserts a task row (`status = QUEUED`) into Supabase.
  - A lightweight Supabase Edge Function (authenticated via user JWT) validates ownership and dispatches a **GitHub Actions `workflow_dispatch`** or dedicated **Cloud Container Worker** job using server-side secrets.
  - The worker runs in an **isolated workspace** (`/tmp/agenthub/<task_id>`) per execution, creates/checks out a dedicated feature branch (`agenthub/<task-slug>-<short-id>`), and streams structured logs + status transitions back to Supabase via a server-scoped worker token.
- **Lifecycle States:**
  `QUEUED` -> `STARTING` -> `CLONING` -> `CODING` -> `TESTING` -> `BUILDING_PREVIEW` -> `REVIEW_REQUIRED` -> `REVISION_REQUESTED` -> `APPROVED` -> `PUSHING` -> `PR_CREATED` -> `COMPLETED` (plus `FAILED` / `CANCELLED`).
- **Timeouts, Cancellation & Cleanup:**
  - Enforced per-job timeout (e.g., 20 minutes configurable) and cancellation flag polled by the worker before/during major steps.
  - Ephemeral workspaces are destroyed on job exit; preview deployments follow a configurable TTL retention policy (e.g., 7 days after completion/cancellation).

---

## 2. Antigravity / Gemini Provider Integration (Phase 3)

Maintain a strict provider abstraction (`CodingProvider` protocol on iOS & worker) with three distinct implementations:

1. **`GeminiProvider`**:
   - Calls Google Gemini API (server-side API key) with repository tree context, project instructions (`CLAUDE.md` / `AGENTS.md` / `README.md`), conversation history, and structured file-edit tool calling.
2. **`AntigravitySDKProvider`**:
   - Integrates with the Antigravity SDK / agent runtime inside the cloud worker container to perform multi-step file inspection, tool invocation, and test execution.
   - **Explicit boundary:** `AntigravitySDKProvider` is an SDK runtime adapter, *not* a managed Google Remote Agents API.
3. **`FutureManagedAntigravityProvider`**:
   - Reserved adapter for a future managed remote-agent service endpoint when available.
   - Kept decoupled behind the same `CodingProvider` contract so switching or adding managed cloud agents requires zero UI changes.

- **Security:** AI API keys never enter the iOS bundle or Supabase public tables; they live strictly in server-side secret storage (GitHub Actions Secrets / Vault).

---

## 3. GitHub Repository Access (Phase 2 & 3)

- **Least-Privilege GitHub App:**
  - Users connect repositories via a GitHub App installation (scoped to selected repos only, never broad personal access tokens on the client).
  - Installation tokens are minted server-side for the specific repository and short-lived per worker job.
- **Branch Isolation:**
  - Workers never commit directly to `main` or `master`.
  - Every task operates on an isolated feature branch (`agenthub/...`).
  - Subsequent revision rounds check out and continue from the task's existing feature branch so incremental changes accumulate cleanly.

---

## 4. Preview Deployment (Phase 4)

- **Framework Detection & Build:**
  - Worker inspects `package.json`, `vite.config.*`, `next.config.*`, `astro.config.*`, etc. to detect framework (`Next.js`, `Vite`, `React`, `Static Web`) and run install/lint/build commands.
- **Cloud Preview Hosting:**
  - Modified feature branch build output (or preview branch) is deployed to a temporary cloud preview environment (e.g., Vercel Preview Deployment via server-side token or isolated preview container behind HTTPS).
  - **Strict rules:**
    - Never return `localhost` or `127.0.0.1` URLs to iOS.
    - Always return a secure `https://` preview URL stored on the `tasks` record in Supabase (along with `preview_status`, `preview_build_logs`, and `preview_revision`).
    - Never expose private repo source, `.env` secrets, or deployment credentials in client-visible logs or preview metadata.

---

## 5. Iterative User Feedback (Phase 4 & 5)

- Once the preview deployment succeeds, the worker updates task status to `REVIEW_REQUIRED` and inserts an assistant message:
  > `"Your latest version is ready! Review the preview. Would you like any changes?"`
- In the iOS app, the user chooses:
  - **Open Preview**: Opens the secure HTTPS preview URL inside the Preview Browser (or Safari).
  - **Request Changes**: Opens the conversation composer, preserves full task + message history, appends the user's feedback, sets status to `REVISION_REQUESTED`, and re-triggers the cloud worker on the existing feature branch.
  - **Approve Version**: Moves the task to `APPROVED` and reveals the final review & GitHub workflow.
- Multiple revision rounds are tracked (`revisionCount`, per-revision preview URLs, and conversation messages).

---

## 6. Approval and Pull Request Workflow (Phase 5)

- Upon `Approve Version`, iOS displays:
  - Final summary of modified/added/deleted files
  - Automated test & lint results
  - Full syntax-highlighted Git diff
- User explicitly confirms **Commit & Push to Feature Branch** (`APPROVED` -> `PUSHING`).
- Once pushed, iOS offers **Create GitHub Pull Request** (`PR_CREATED` -> `COMPLETED`) against the target base branch.
- **Safety Gate:** AgentHub **never** merges into `main` or deploys to production automatically; merging remains an explicit user action in GitHub or a future protected confirmation flow.

---

## Phase Roadmap

| Phase | Scope | Status |
|---|---|---|
| **Phase 1** | **Native iOS App Foundation (SwiftUI, MVVM, Mock Services, All 9 Screens, Unit Tests, Xcode Project)** | **Completed** |
| **Phase 2** | **Supabase Schema, Auth, RLS, Task Queue, Edge Functions & GitHub App Repository Sync** | **Completed** |
| **Phase 3** | **Cloud Worker Runner (GitHub Actions) + `GeminiProvider`, `AntigravitySDKProvider` & `FutureManagedAntigravityProvider`** | **Completed** |
| **Phase 4** | **Automated Live Preview Deployment (Vercel / Webhook), Retention Cleanup & iOS Live Streaming** | **Completed** |
| **Phase 5** | **Multi-Round Iterative Revisions, Cumulative Git Diff Sync & GitHub PR Approval Workflow** | **Completed** |
| **Phase 6** | **End-to-End Hardening, Preview Retention Cron, State Guards & Security Audit** | **Completed** |
