FROM node:22-bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    AGENTHUB_WORKSPACE_ROOT=/tmp/agenthub-workspaces \
    AGENTHUB_PYTHON_BIN=python3 \
    AGY_CLI_DISABLE_AUTO_UPDATE=true \
    ANTIGRAVITY_RUNNER=agy_cli \
    PORT=8080

RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    curl \
    ca-certificates \
    python3 \
    python3-pip \
    dbus-user-session \
    gnome-keyring \
    libsecret-1-0 \
    && rm -rf /var/lib/apt/lists/*

# Install legacy google-antigravity Python SDK (only used for explicit API-key / Vertex modes)
RUN pip3 install --no-cache-dir --break-system-packages google-antigravity

WORKDIR /app

COPY package.json ./
COPY src ./src

RUN useradd --create-home --shell /bin/bash agenthub \
    && mkdir -p /tmp/agenthub-workspaces /home/agenthub/.local/bin \
    && chown -R agenthub:agenthub /app /tmp/agenthub-workspaces /home/agenthub

USER agenthub
ENV HOME=/home/agenthub \
    PATH="/home/agenthub/.local/bin:${PATH}"

# Install official Google Antigravity CLI (`agy`) without baking any credentials into the image
RUN curl -fsSL https://antigravity.google/cli/install.sh | bash || true

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD curl -fsS http://127.0.0.1:${PORT}/health || exit 1

CMD ["node", "src/worker-server.mjs"]
