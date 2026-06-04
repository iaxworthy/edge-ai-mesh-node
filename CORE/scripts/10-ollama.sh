#!/usr/bin/env bash
# CORE/scripts/10-ollama.sh
# Install Ollama (ARM64) and pull the models listed in node.yaml.
source "$(dirname "$0")/lib/common.sh"
require_root

step "Installing Ollama"
if ! command -v ollama >/dev/null 2>&1; then
  curl -fsSL https://ollama.com/install.sh | sh
else
  ok "Ollama already installed ($(ollama --version 2>/dev/null || echo unknown))"
fi

# Make Ollama reachable on the LAN so the dashboard / fleet can use it.
step "Configuring Ollama service (listen on LAN)"
mkdir -p /etc/systemd/system/ollama.service.d
cat >/etc/systemd/system/ollama.service.d/override.conf <<'EOF'
[Service]
Environment="OLLAMA_HOST=0.0.0.0:11434"
# Keep one model resident; unload others to save RAM on the Pi.
Environment="OLLAMA_KEEP_ALIVE=10m"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
EOF
systemctl daemon-reload
systemctl enable --now ollama
sleep 3

step "Pulling models from node.yaml"
# yq returns one model per line.
if command -v yq >/dev/null 2>&1 && [ -f "$NODE_CONFIG" ]; then
  mapfile -t MODELS < <(yq -r '.slm.ollama_models[]' "$NODE_CONFIG" 2>/dev/null || true)
else
  MODELS=("qwen2.5:3b")
fi

for m in "${MODELS[@]}"; do
  [ -z "$m" ] && continue
  log "ollama pull $m"
  sudo -u "$EDGE_USER" ollama pull "$m" || warn "pull failed: $m"
done

ok "Ollama ready. Test:  ollama run $(cfg slm.default_model qwen2.5:3b) 'hello'"
