#!/usr/bin/env bash
# Turnkey setup script for a persistent Ubuntu/Debian Linux cloud VM running
# SparkFlow's Antigravity ACP worker (`agy acp`) with Google AI Pro OAuth,
# Caddy HTTPS reverse proxy, UFW firewall, persistent disk storage, and systemd.
#
# Run on a fresh Ubuntu 24.04 / Debian 12 VM (x86_64 or arm64) as a non-root user
# with sudo privileges:
#   SPARKFLOW_WORKER_DOMAIN=worker.example.com bash cloud-worker/scripts/setup-persistent-vm-agy.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKER_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
WORKSPACE_DIR="${SPARKFLOW_WORKSPACE_DIR:-/var/lib/sparkflow/workspaces}"
CONFIG_DIR="$HOME/.config"
ENV_FILE="$CONFIG_DIR/sparkflow-worker.env"
SYSTEMD_USER_DIR="$CONFIG_DIR/systemd/user"
SERVICE_FILE="$SYSTEMD_USER_DIR/sparkflow-worker.service"
WORKER_DOMAIN="${SPARKFLOW_WORKER_DOMAIN:-}"

echo "=== SparkFlow Phase 3 — Persistent Cloud VM Setup (Google AI Pro + agy ACP) ==="

if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update
  sudo apt-get install -y --no-install-recommends \
    git curl ca-certificates gnupg ufw dbus-user-session gnome-keyring libsecret-1-0 debian-keyring debian-archive-keyring apt-transport-https

  # Install Node.js 22 LTS if missing or older than v22
  NEED_NODE=true
  if command -v node >/dev/null 2>&1; then
    NODE_MAJOR="$(node -v | sed -E 's/^v([0-9]+).*/\1/')"
    if [ "${NODE_MAJOR:-0}" -ge 22 ]; then
      NEED_NODE=false
    fi
  fi
  if [ "$NEED_NODE" = true ]; then
    echo "Installing Node.js 22 LTS..."
    curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
    sudo apt-get install -y --no-install-recommends nodejs
  fi

  # Install Caddy for automatic Let's Encrypt HTTPS reverse proxy
  if ! command -v caddy >/dev/null 2>&1; then
    echo "Installing Caddy TLS reverse proxy..."
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | sudo gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | sudo tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
    sudo apt-get update
    sudo apt-get install -y --no-install-recommends caddy
  fi
fi

# Install cloud-worker runtime dependencies
if [ -f "$WORKER_DIR/package-lock.json" ]; then
  (cd "$WORKER_DIR" && npm ci --omit=dev)
else
  (cd "$WORKER_DIR" && npm install --omit=dev)
fi

# Install official Google Antigravity CLI (`agy`) supporting both linux_amd64 and linux_arm64
if ! command -v agy >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/agy" ]; then
  echo "Installing official Google Antigravity CLI (agy)..."
  curl -fsSL https://antigravity.google/cli/install.sh | bash
fi

export PATH="$HOME/.local/bin:$PATH"
export AGY_CLI_DISABLE_AUTO_UPDATE=true

# Persistent storage for repositories, ACP sessions, and checkpoints
sudo mkdir -p "$WORKSPACE_DIR"
sudo chown -R "$USER:$USER" "$WORKSPACE_DIR"

# Keep user systemd + D-Bus + GNOME Keyring alive permanently across SSH logout/reboots
if command -v loginctl >/dev/null 2>&1; then
  sudo loginctl enable-linger "$USER" || true
fi
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "${XDG_RUNTIME_DIR}/bus" ]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=${XDG_RUNTIME_DIR}/bus"
fi

# Configure UFW Firewall: only SSH (22) and HTTPS/ACME (80, 443) exposed; port 8080 remains private on 127.0.0.1
if command -v ufw >/dev/null 2>&1; then
  echo "Configuring UFW firewall (22/tcp, 80/tcp, 443/tcp only; 8080 kept loopback-only)..."
  sudo ufw default deny incoming
  sudo ufw default allow outgoing
  sudo ufw allow OpenSSH
  sudo ufw allow 80/tcp
  sudo ufw allow 443/tcp
  sudo ufw --force enable
fi

# Auto-derive sslip.io HTTPS domain from public IPv4 if no custom domain was specified
if [ -z "$WORKER_DOMAIN" ]; then
  PUBLIC_IP="$(curl -4 -fsS https://api.ipify.org 2>/dev/null || true)"
  if [ -n "$PUBLIC_IP" ]; then
    WORKER_DOMAIN="${PUBLIC_IP}.sslip.io"
  fi
fi

if [ -n "$WORKER_DOMAIN" ] && command -v caddy >/dev/null 2>&1; then
  echo "Configuring Caddy HTTPS reverse proxy for https://${WORKER_DOMAIN} -> 127.0.0.1:8080 ..."
  sudo tee /etc/caddy/Caddyfile >/dev/null <<EOF
${WORKER_DOMAIN} {
    reverse_proxy 127.0.0.1:8080 {
        header_up X-Forwarded-Proto https
    }
}
EOF
  sudo systemctl enable caddy
  sudo systemctl restart caddy
fi

mkdir -p "$CONFIG_DIR" "$SYSTEMD_USER_DIR"

if [ ! -f "$ENV_FILE" ]; then
  cat > "$ENV_FILE" <<EOF
# SparkFlow Persistent Worker Runtime Configuration (chmod 600)
HOST=127.0.0.1
PORT=8080
SUPABASE_URL=https://YOUR_PROJECT.supabase.co
SUPABASE_SERVICE_ROLE_KEY=REPLACE_WITH_SERVICE_ROLE_KEY
AGENTHUB_WORKER_CALLBACK_SECRET=REPLACE_WITH_CALLBACK_SECRET
AGENTHUB_WORKER_NAME=sparkflow-vm-1
AGENTHUB_WORKER_PUBLIC_URL=${WORKER_DOMAIN:+https://${WORKER_DOMAIN}}
AGENTHUB_WORKSPACE_ROOT=${WORKSPACE_DIR}
AGENTHUB_PERSIST_WORKSPACES=true
ANTIGRAVITY_RUNNER=acp
AGY_CLI_DISABLE_AUTO_UPDATE=true
AGENTHUB_IDLE_SHUTDOWN_MINUTES=0
# Optional only if you want Vercel cloud web previews:
# VERCEL_TOKEN=REPLACE_WITH_VERCEL_TOKEN
EOF
  chmod 600 "$ENV_FILE"
  echo "Created template env file at $ENV_FILE (fill in SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, AGENTHUB_WORKER_CALLBACK_SECRET)."
fi

cat > "$SERVICE_FILE" <<EOF
[Unit]
Description=SparkFlow Persistent Antigravity ACP Worker
After=network-online.target dbus.service
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${WORKER_DIR}
Environment=PATH=${HOME}/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
EnvironmentFile=${ENV_FILE}
ExecStart=/usr/bin/node ${WORKER_DIR}/src/worker-server.mjs
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable sparkflow-worker.service

if ! agy login --status >/dev/null 2>&1; then
  echo ""
  echo "=== MANUAL AUTHENTICATION STEP REQUIRED ON THIS VM ==="
  echo "Authenticate directly with your Google AI Pro account (never copy tokens from laptop):"
  echo "  export \$(dbus-launch)"
  echo "  gnome-keyring-daemon --unlock || true"
  echo "  agy login --no-browser"
  echo ""
  echo "After authenticating and editing ${ENV_FILE}, start & verify the persistent service:"
  echo "  agy login --status"
  echo "  agy usage"
  echo "  systemctl --user restart sparkflow-worker.service"
  echo "  systemctl --user status sparkflow-worker.service"
  [ -n "$WORKER_DOMAIN" ] && echo "  curl -fsS https://${WORKER_DOMAIN}/health"
  exit 0
fi

systemctl --user restart sparkflow-worker.service
sleep 2
systemctl --user status sparkflow-worker.service --no-pager || true
[ -n "$WORKER_DOMAIN" ] && curl -fsS "https://${WORKER_DOMAIN}/health" || true
echo ""
echo "=== Setup complete. Verify worker online status in Supabase public.cloud_workers. ==="
