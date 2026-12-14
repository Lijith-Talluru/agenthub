# SparkFlow Phase 3 — Persistent Cloud VM Cost Comparison & Deployment Guide

## 1. Verified Hosting Cost Comparison (Persistent Linux VM)

SparkFlow's persistent ACP worker (`worker-server.mjs` + `agy acp`) needs:
- **64-bit Ubuntu/Debian Linux (`amd64` or `arm64`)** — `agy` CLI natively publishes both `linux_amd64` and `linux_arm64` binaries (`install.sh` verified).
- **Minimum 1–4 GB RAM** (Node 22 + `agy acp` + repository build/test subprocesses; 512 MB RAM droplets frequently OOM during `npm install` / TypeScript / Next.js builds).
- **Persistent Block/SSD Storage (20–40 GB+)** for Git clones, `node_modules`, and `agy` ACP session state across restarts.
- **Zero hidden IPv4 or bandwidth surprises**.

| Provider & Plan | Specs | VM Monthly Cost | Disk / Storage Cost | Bandwidth Included & Overage | Extra Charges / Catch | Suitability |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Oracle Cloud Infrastructure (OCI) — Always Free Ampere A1** (`VM.Standard.A1.Flex`, Home Region) | Up to 2 OCPU (`arm64`), **12 GB RAM** | **$0.00 / mo** (Always Free limit; pay-as-you-go charges apply only if exceeding 2 OCPU / 12 GB cap) | **Up to 200 GB Block Storage included ($0.00)** | **10 TB / mo outbound free** (inbound free) | Requires credit card verification for account creation; capacity in popular free home regions (`ap-hyderabad-1` / `us-ashburn-1`) can be scarce without PAYG upgrade (stays $0 if strictly within Always Free limits) | **Best $0 option** (highest RAM & free egress if capacity available in Home Region) |
| **Hetzner Cloud — CX22** (Germany / Finland EU) | 2 shared vCPU (`x86_64`), **4 GB RAM** | **€3.79 / mo (~$4.10 USD excl. VAT)** | **40 GB NVMe/SSD included** | **20 TB / mo outbound free** (inbound free; US East/West ~1 TB included, ~20% higher VM price) | **+$0 extra** for IPv4 (or `-€0.50/mo` if IPv6-only); snapshots ~€0.011/GB/mo if enabled | **Best lowest-cost paid reliable option** (zero IPv4 surprise, huge 4 GB RAM + 40 GB SSD + 20 TB bandwidth) |
| **Google Cloud — `e2-micro`** (`us-central1` / `us-west1` / `us-east1` Always Free) | 2 shared vCPU (burstable `0.25` sustained), **1 GB RAM** | **$0.00 compute** (within 1 instance/mo Always Free) | **30 GB `pd-standard` ($0.00)** (`pd-balanced`/`pd-ssd` billed ~$0.10/GB/mo) | **1 GB / mo North America egress free**; **~$0.12/GB** thereafter | **External IPv4 billed ~$3.65/mo** on 24/7 VMs unless IPv6-only; **1 GB/mo egress limit** easily exceeded by `git`/`npm`/Vercel uploads | **Not recommended** (`1 GB` RAM tight for builds + `$3.65/mo` IPv4 + `1 GB` egress trap) |
| **DigitalOcean — Regular Droplet** | 1 vCPU, 1 GiB RAM ($4 plan has only 512 MiB) | **$6.00 / mo** ($4/mo for 512 MiB) | **25 GiB SSD included** ($4 plan has 10 GiB) | **1,000 GiB outbound free** (500 GiB on $4 plan); overage $0.01/GiB | Backups (+20%) optional | More expensive for 4× less RAM than Hetzner CX22 |
| **AWS Lightsail** | 2 vCPU, 512 MB RAM (or 2 GB @ $10–$12/mo) | **$5.00 / mo** with IPv4 ($3.50 IPv6-only for 512 MB) | **20 GB SSD included** | **1 TB outbound transfer included** | Static IPv4 free only while attached to running instance; 512 MB RAM too small for Next.js/Vite builds | Higher cost for usable ≥2 GB RAM |

### Recommendation
1. **Lowest-cost reliable paid option:** **Hetzner Cloud CX22** (~**€3.79/mo**, 4 GB RAM, 40 GB SSD, 20 TB bandwidth, 1 IPv4 included — no hidden IPv4 or 1 GB bandwidth charges).
2. **Lowest-cost $0 option:** **Oracle Cloud Always Free `VM.Standard.A1.Flex`** (within the **2 OCPU / 12 GB RAM / 200 GB Disk / 10 TB egress** Always Free allocation — verified compatible because `agy` publishes `linux_arm64` native builds).

> **Important Note on AI Quota & Limits:** Even on a 24/7 persistent VM, **execution is NOT unlimited**: Antigravity requests are strictly bounded by your **Google AI Pro** rolling 5-hour and weekly quota windows (as reported live by `agy usage`).

---

## 2. Deployment & Security Steps

1. **Provision an Ubuntu 24.04 LTS VM** (Hetzner CX22 or OCI Always Free A1) and SSH in:
   ```bash
   ssh ubuntu@<VM_PUBLIC_IP>
   ```
2. **Clone SparkFlow onto the VM:**
   ```bash
   git clone https://github.com/Lijith-Talluru/agenthub.git ~/sparkflow
   cd ~/sparkflow
   ```
3. **Run the automated hardening & systemd setup script:**
   ```bash
   bash cloud-worker/scripts/setup-persistent-vm-agy.sh
   ```
   This installs Node 22, official `agy` CLI (`linux_amd64` / `linux_arm64`), D-Bus + GNOME Keyring, Caddy automatic HTTPS TLS (`https://<PUBLIC_IP>.sslip.io` or custom `SPARKFLOW_WORKER_DOMAIN`), configures UFW (blocking external port `8080`), binds `worker-server.mjs` to `127.0.0.1:8080`, creates persistent workspace storage at `/var/lib/sparkflow/workspaces`, enables `loginctl enable-linger`, and installs `systemd --user` unit `sparkflow-worker.service`.
4. **Authenticate `agy` natively on the cloud VM (never extract/copy tokens from your laptop):**
   ```bash
   export $(dbus-launch)
   gnome-keyring-daemon --unlock || true
   agy login --no-browser
   agy login --status
   agy usage
   ```
5. **Configure secrets in `~/.config/sparkflow-worker.env` (`chmod 600`):**
   - `SUPABASE_URL`
   - `SUPABASE_SERVICE_ROLE_KEY`
   - `AGENTHUB_WORKER_CALLBACK_SECRET` (must match Supabase Edge Function secret `AGENTHUB_WORKER_CALLBACK_SECRET`)
   - `AGENTHUB_WORKER_PUBLIC_URL=https://<your-domain-or-ip.sslip.io>`
   - Keep `ANTIGRAVITY_RUNNER=acp`, `AGENTHUB_PERSIST_WORKSPACES=true`, `AGENTHUB_IDLE_SHUTDOWN_MINUTES=0`
   - Leave `GEMINI_API_KEY` and `GOOGLE_APPLICATION_CREDENTIALS` **unset** so zero API/Vertex billing occurs.
6. **Start & verify systemd + Supabase registration:**
   ```bash
   systemctl --user restart sparkflow-worker.service
   systemctl --user status sparkflow-worker.service
   curl -fsS https://<your-domain-or-ip.sslip.io>/health
   ```
   Confirm `public.cloud_workers` shows `status = 'online'` and your `endpoint_url`.
