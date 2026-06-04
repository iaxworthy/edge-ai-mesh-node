#!/usr/bin/env bash
# CORE/scripts/provision.sh
# One-shot provisioner. Reads a node.yaml, installs /etc/edge-ai/node.yaml,
# then runs each CORE module that is enabled in the config. Idempotent: safe
# to re-run after editing node.yaml.
#
# Usage:
#   sudo ./provision.sh /path/to/node.yaml
#   sudo ./provision.sh                      # uses ./node.yaml if present
source "$(dirname "$0")/lib/common.sh"
require_root

SRC_CFG="${1:-}"
if [ -z "$SRC_CFG" ]; then
  for cand in "./node.yaml" "../node.yaml" "../../node.yaml"; do
    [ -f "$cand" ] && { SRC_CFG="$cand"; break; }
  done
fi
[ -f "$SRC_CFG" ] || die "No node.yaml found. Pass one: sudo ./provision.sh node.yaml"

step "Installing node config -> $NODE_CONFIG"
mkdir -p "$EDGE_ETC"
install -m 0644 "$SRC_CFG" "$NODE_CONFIG"

# yq must exist before we gate modules, or everything reads as disabled.
ensure_yq

ok "Using profile: $(cfg node.id) ($(cfg node.name))"

SCRIPTS="$(dirname "$0")"
run_if() {
  # run_if <module-key> <script>
  local key="$1" script="$2"
  if [ "$(cfg "modules.$key" false)" = "true" ]; then
    step "MODULE: $key"
    bash "$SCRIPTS/$script"
  else
    warn "skip $key (disabled in node.yaml)"
  fi
}

echo "Provisioning node on: $(pi_model)"

run_if base_system 00-base-system.sh
run_if ollama      10-ollama.sh
run_if llamacpp    20-llamacpp.sh
run_if meshtastic  30-meshtastic.sh
run_if mqtt_broker 40-mqtt-broker.sh
run_if fleet_agent 50-fleet-agent.sh
run_if dashboard   60-dashboard.sh
run_if github_sync 70-github-sync.sh
run_if mesh_ai     80-mesh-ai-bridge.sh

echo
ok "================ PROVISION COMPLETE ================"
ok "Node id   : $(cfg node.id)"
ok "Dashboard : http://$(cfg node.id).local:$(cfg dashboard.port 8080)/"
ok "Fleet bus : mosquitto_sub -h $(cfg fleet.broker_host localhost) -t '$(cfg fleet.namespace fleet/edgeai)/#' -v"
ok "Models    : ollama list"
ok "Reboot recommended if SPI/I2C (Meshtastic HAT) was just enabled."
