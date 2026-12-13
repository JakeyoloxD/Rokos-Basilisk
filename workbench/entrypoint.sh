#!/usr/bin/env bash
# First boot: install Hermes into the persistent volume and wire it to the
# in-stack model, REA, and ICM. Later boots: skip what's already done.
# Then idle so `docker compose exec workbench hermes` gives you the TUI.
set -uo pipefail

export HOME=/root
export PATH="/root/.local/bin:$HOME/.hermes/hermes-agent/.hermes/bin:$PATH"
OLLAMA_BASE_URL="${OLLAMA_BASE_URL:-http://ollama:11434}"
MODEL="${BASILISK_MODEL:-qwen3.8:27b}"
ICM_REPO="${ICM_REPO:-https://github.com/JakeyoloxD/icm-architect}"

log(){ printf '[workbench] %s\n' "$*"; }

# ---- 1. Install Hermes into the volume (first boot only) ------------------
if ! command -v hermes >/dev/null 2>&1; then
  log "Installing Hermes (first boot)..."
  curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash || log "hermes install returned nonzero"
  export PATH="/root/.local/bin:$PATH"
fi
command -v hermes >/dev/null 2>&1 || { log "Hermes not on PATH after install; sleeping so you can exec in and debug"; exec sleep infinity; }

# ---- 2. Point Hermes at the in-stack model --------------------------------
mkdir -p "$HOME/.hermes"
if [ ! -f "$HOME/.hermes/config.yaml" ] || ! grep -q "ollama" "$HOME/.hermes/config.yaml" 2>/dev/null; then
  log "Writing Hermes model config -> $OLLAMA_BASE_URL ($MODEL)"
  cat > "$HOME/.hermes/config.yaml" <<EOF
model:
  provider: ollama-launch
  base_url: ${OLLAMA_BASE_URL}/v1
providers:
  ollama-launch:
    name: Ollama
    api: ${OLLAMA_BASE_URL}/v1
    default_model: ${MODEL}
EOF
fi

# ---- 3. Register REA as an MCP server (idempotent) ------------------------
if ! hermes mcp list 2>/dev/null | grep -qi '\brea\b'; then
  log "Registering REA MCP server"
  hermes mcp add rea --command rea --args "--mcp" 2>&1 | sed 's/^/[workbench] /' || true
fi

# ---- 4. Install the ICM skill (idempotent) --------------------------------
if [ ! -d "$HOME/.hermes/skills/icm-architect" ]; then
  log "Installing ICM skill from $ICM_REPO"
  git clone --depth 1 "$ICM_REPO" "$HOME/.hermes/skills/icm-architect" 2>&1 | sed 's/^/[workbench] /' || true
fi

log "Ready. Attach with:  docker compose exec workbench hermes"
exec sleep infinity
