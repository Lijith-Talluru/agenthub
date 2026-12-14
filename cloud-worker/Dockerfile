FROM node:22-bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    AGENTHUB_WORKSPACE_ROOT=/tmp/agenthub-workspaces \
    AGENTHUB_PYTHON_BIN=python3 \
    PORT=8080

RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    curl \
    ca-certificates \
    python3 \
    python3-pip \
    && rm -rf /var/lib/apt/lists/*

# Install official Google Antigravity Python SDK into container image (no secrets baked in)
RUN pip3 install --no-cache-dir --break-system-packages google-antigravity

WORKDIR /app

COPY package.json ./
COPY src ./src

RUN useradd --create-home --shell /bin/bash agenthub \
    && mkdir -p /tmp/agenthub-workspaces \
    && chown -R agenthub:agenthub /app /tmp/agenthub-workspaces

USER agenthub

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD curl -fsS http://127.0.0.1:${PORT}/health || exit 1

CMD ["node", "src/worker-server.mjs"]
