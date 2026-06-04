#!/usr/bin/env bash
# CORE/scripts/50-fleet-agent.sh
# Install the fleet agent as a systemd service. The agent publishes heartbeat +
# telemetry to MQTT, maintains a local fleet-state.json, and relays learnings.
source "$(dirname "$0")/lib/common.sh"
require_root

CORE="$(core_dir)"

step "Installing Python deps for the fleet agent"
pip3 install --break-system-packages paho-mqtt psutil pyyaml requests

step "Deploying fleet agent"
install -d "$EDGE_OPT/agent"
install -m 0755 "$CORE/fleet/agent/fleet_agent.py" "$EDGE_OPT/agent/fleet_agent.py"

step "Creating systemd service"
cat >/etc/systemd/system/edge-fleet-agent.service <<EOF
[Unit]
Description=Edge AI fleet agent (heartbeat/telemetry/learning sync over MQTT)
After=network-online.target mosquitto.service
Wants=network-online.target

[Service]
Type=simple
User=$EDGE_USER
Environment=NODE_CONFIG=$NODE_CONFIG
ExecStart=/usr/bin/python3 $EDGE_OPT/agent/fleet_agent.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now edge-fleet-agent
sleep 2
systemctl --no-pager --full status edge-fleet-agent | head -n 12 || true
ok "Fleet agent running. State file: $EDGE_OPT/state/fleet-state.json"
