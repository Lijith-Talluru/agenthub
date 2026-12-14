#!/usr/bin/env bash
# Setup script for a persistent Ubuntu/Debian cloud VM running SparkFlow's
# Antigravity CLI worker (`agy -p`) authenticated via Google AI Pro OAuth.
#
# Run as the non-root worker user (with sudo for system packages).
set -euo pipefail

echo "=== SparkFlow Persistent Cloud VM Setup (Google AI Pro + agy CLI) ==="

if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update
  sudo apt-get install -y --no-install-recommends \
    git curl ca-certificates dbus-user-session gnome-keyring libsecret-1-0
fi

if ! command -v node >/dev/null 2>&1; then
  echo "Node.js >= 22 is required. Install Node 22 before starting worker-server.mjs." >&2
  exit 1
fi

if ! command -v agy >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/agy" ]; then
  echo "Installing official Google Antigravity CLI (agy)..."
  curl -fsSL https://antigravity.google/cli/install.sh | bash
fi

export PATH="$HOME/.local/bin:$PATH"
export AGY_CLI_DISABLE_AUTO_UPDATE=true

echo "Enabling systemd user linger so D-Bus & Secret Service stay alive after SSH logout..."
if command -v loginctl >/dev/null 2>&1; then
  sudo loginctl enable-linger "$USER" || true
fi

if ! agy login --status >/dev/null 2>&1; then
  echo ""
  echo "Next: authenticate agy once with your Google AI Pro account."
  echo "On a headless SSH VM, initialize D-Bus + keyring and run:"
  echo "  export \$(dbus-launch)"
  echo "  agy login --no-browser"
  echo ""
  echo "Then verify with:"
  echo "  agy login --status"
  echo "  agy usage"
  exit 0
fi

echo "Authenticated status:"
agy login --status
echo "Subscription quota:"
agy usage || true

cat <<'ENVNOTE'

Create ~/.config/sparkflow-worker.env (chmod 600) with ONLY required runtime variables:
  SUPABASE_URL=https://YOUR_PROJECT.supabase.co
  SUPABASE_SERVICE_ROLE_KEY=your_service_role_key
  AGENTHUB_WORKER_CALLBACK_SECRET=your_callback_secret
  AGENTHUB_WORKER_NAME=persistent-vm-1
  AGENTHUB_WORKER_PUBLIC_URL=https://your-worker.example.com
  ANTIGRAVITY_RUNNER=agy_cli
  AGY_CLI_DISABLE_AUTO_UPDATE=true
  AGENTHUB_IDLE_SHUTDOWN_MINUTES=0

Never set GEMINI_API_KEY or GOOGLE_APPLICATION_CREDENTIALS if you want agy to bill ONLY your Google AI Pro subscription.

Start worker:
  cd cloud-worker && node src/worker-server.mjs
ENVNOTE
