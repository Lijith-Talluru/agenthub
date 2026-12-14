# SparkFlow — Zero-Cost Windows Laptop Execution Setup (₹0)

This guide turns your Windows laptop into a **₹0-cost persistent Google Antigravity execution server** controllable from your SparkFlow iPhone app from anywhere in the world.

---

## 1. Architecture Overview

```text
iPhone (SparkFlow App)
  │  Supabase Auth JWT
  ▼
Supabase Edge Functions (dispatch-task, manage-permissions, manage-prompts)
  │  HTTPS POST + HMAC-SHA256 (X-AgentHub-Signature)
  ▼
Cloudflare Tunnel Free (cloudflared.exe)
  │  Encrypted outbound-only tunnel (zero router port forwarding, no public IP needed)
  ▼
Windows Laptop (127.0.0.1:8080 only)
  ├─ cloud-worker/src/windows-host.mjs
  ├─ cloud-worker/src/worker-server.mjs (fail-closed HMAC verification)
  ├─ Official `agy acp` child process (uses your Windows Google OAuth session)
  └─ Persistent Git workspaces in %LOCALAPPDATA%\SparkFlow\workspaces
```

### Why this respects all constraints and costs ₹0
- **₹0 compute & tunnel cost:** Uses your own Windows laptop + Cloudflare's free tunnel (`trycloudflare.com` quick tunnel or free Cloudflare Named Tunnel with a domain you already own).
- **Real Antigravity engine:** Runs official `agy acp` authenticated via `agy login` in your Windows user session — never substitutes Gemini API keys or Vertex billing.
- **No exposed ports:** `windows-host.mjs` refuses to bind to `0.0.0.0` or any public interface; it listens strictly on `127.0.0.1:8080`.
- **Fail-closed security:** All inbound `/dispatch`, `/permission-decision`, and `/task-control` calls require valid `X-AgentHub-Signature` HMAC-SHA256 matching `AGENTHUB_WORKER_CALLBACK_SECRET` (minimum 16 chars).

---

## 2. Why Interactive Logon Task (Not Windows Service as `SYSTEM`)

On Windows, `agy login` stores Google OAuth credentials in **your user account's Windows Credential Manager**.
- A background Windows Service running as `NT AUTHORITY\SYSTEM` **cannot** access your personal Google OAuth token.
- Therefore, `setup-windows-host.ps1` registers a Windows Task Scheduler job (`SparkFlowAntigravityWorker`) triggered **AtLogOn** in your signed-in user session, with automatic restart on failure.

---

## 3. Setup Steps

### Step 1 — Verify `agy` login
Open PowerShell on Windows and confirm you are signed into Antigravity:

```powershell
agy login --status
```

If not signed in, run `agy login` and complete Google OAuth in your browser.

### Step 2 — Run the Windows setup script
From the repository root:

```powershell
powershell -ExecutionPolicy Bypass -File .\cloud-worker\scripts\setup-windows-host.ps1
```

What this script does:
1. Creates `%LOCALAPPDATA%\SparkFlow\{bin,workspaces,logs}` (outside the Git repo).
2. Downloads official `cloudflared.exe` into `%LOCALAPPDATA%\SparkFlow\bin\cloudflared.exe` if not already installed.
3. Runs `npm install --omit=dev` inside `cloud-worker`.
4. Creates `%LOCALAPPDATA%\SparkFlow\worker.env` with strict user-only file permissions (`icacls`).
5. Sets AC plugged-in standby timeout to `0` (`powercfg /change standby-timeout-ac 0`) so the laptop stays awake while plugged in.
6. Registers Scheduled Task `SparkFlowAntigravityWorker`.

### Step 3 — Populate private secrets in `%LOCALAPPDATA%\SparkFlow\worker.env`
Open `%LOCALAPPDATA%\SparkFlow\worker.env` (never commit this file!) and fill in:
- `SUPABASE_SERVICE_ROLE_KEY` — from Supabase Project Settings → API (`service_role` / secret key).
- `AGENTHUB_WORKER_CALLBACK_SECRET` — must match the `AGENTHUB_WORKER_CALLBACK_SECRET` secret already set in Supabase Edge Functions.

### Step 4 — Start the host
Run interactively to watch logs first:

```powershell
node .\cloud-worker\src\windows-host.mjs
```

Or start via Windows Task Scheduler:

```powershell
Start-ScheduledTask -TaskName SparkFlowAntigravityWorker
```

Check logs anytime at:
```powershell
Get-Content "$env:LOCALAPPDATA\SparkFlow\logs\worker.log" -Wait -Tail 50
```

---

## 4. Free Quick Tunnel vs Free Named Tunnel

- **Default (Zero configuration):** `windows-host.mjs` starts `cloudflared tunnel --no-autoupdate --url http://127.0.0.1:8080`, parses the assigned `https://<random>.trycloudflare.com` URL, updates `public.cloud_workers.endpoint_url`, and keeps heartbeating every 25s. If Windows restarts and gets a new Quick Tunnel URL, `windows-host.mjs` updates Supabase automatically! Note: Cloudflare Quick Tunnels rate-limit rapid consecutive provisioning requests (`429`) and do not carry an SLA; `windows-host.mjs` automatically applies backoff if rate-limited.
- **Optional Fixed Hostname (still ₹0 if you own a domain on Cloudflare DNS — recommended for daily reliability):** Create a free Named Tunnel in Cloudflare Zero Trust (`cloudflared tunnel create sparkflow-win`) and set `CLOUDFLARE_TUNNEL_TOKEN` + `AGENTHUB_WORKER_PUBLIC_URL` in `worker.env`.

---

## 5. Honest Operational Limits & Power Caveats

- Because the worker runs on your **physical Windows laptop**, your laptop must remain **powered on, plugged into AC, connected to the internet, and signed into your Windows account** (locking the screen with `Win+L` is fine; full **Sleep / Hibernate / Shutdown** pauses Node and closes the Cloudflare tunnel until wake).
- Also check Windows Control Panel → Power Options → "Choose what closing the lid does" → set **"When I close the lid (Plugged in)" = Do nothing** if you keep the laptop lid closed while away from home.
- If a run is interrupted mid-task by a reboot or crash, `recoverInterruptedTasks()` automatically runs at startup and resumes or safely fails interrupted tasks from `%LOCALAPPDATA%\SparkFlow\workspaces`.
