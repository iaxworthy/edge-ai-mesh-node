#!/usr/bin/env bash
# CORE/scripts/60-dashboard.sh
# Install the local web dashboard as a systemd service (static HTML + tiny
# Python server that exposes status.json/fleet-state.json and proxies Ollama).
source "$(dirname "$0")/lib/common.sh"
require_root

CORE="$(core_dir)"

step "Deploying dashboard files"
install -d "$EDGE_OPT/dashboard"
install -m 0644 "$CORE/dashboard/index.html" "$EDGE_OPT/dashboard/index.html"
install -m 0755 "$CORE/dashboard/serve.py"   "$EDGE_OPT/dashboard/serve.py"

PORT="$(cfg dashboard.port 8080)"
BIND="$(cfg dashboard.bind 0.0.0.0)"

step "Creating systemd service"
cat >/etc/systemd/system/edge-dashboard.service <<EOF
[Unit]
Description=Edge AI local dashboard
After=network-online.target edge-fleet-agent.service
Wants=network-online.target

[Service]
Type=simple
User=$EDGE_USER
Environment=DASH_PORT=$PORT
Environment=DASH_BIND=$BIND
Environment=STATE_DIR=$EDGE_OPT/state
WorkingDirectory=$EDGE_OPT/dashboard
ExecStart=/usr/bin/python3 $EDGE_OPT/dashboard/serve.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now edge-dashboard
sleep 1
NODE_ID="$(cfg node.id "$(hostname)")"
ok "Dashboard up:  http://${NODE_ID}.local:${PORT}/   (or http://<pi-ip>:${PORT}/)"
