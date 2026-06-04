#!/usr/bin/env bash
# CORE/scripts/80-mesh-ai-bridge.sh
# Install the Meshtastic <-> SLM bridge as a systemd service. People on the
# LoRa mesh can text the node (trigger word, default "ai") and get an answer
# from the on-device model. Every mesh message is recorded for the dashboard
# Mesh panel. See CORE/features/mesh_ai_bridge.py for the logic.
source "$(dirname "$0")/lib/common.sh"
require_root

CORE="$(core_dir)"

step "Python deps for the mesh-AI bridge"
# meshtastic+pyserial only strictly needed for usb mode, but harmless to have.
pip3 install --break-system-packages paho-mqtt pyyaml requests || true
if [ "$(cfg mesh.bridge_mode mqtt)" != "mqtt" ]; then
  # meshtastic pins packaging<25.0, but Debian trixie ships packaging 25.0
  # (system-managed, pip can't downgrade it). Install meshtastic's real deps
  # first, then meshtastic itself with --no-deps to skip the bogus pin.
  pip3 install --break-system-packages bleak dbus-fast pyserial || true
  pip3 install --break-system-packages --no-deps meshtastic || \
    warn "meshtastic lib install failed; usb mode will be unavailable."
fi

step "Deploying mesh-AI bridge"
install -d "$EDGE_OPT/features" "$EDGE_OPT/state/mesh-outbox"
install -m 0755 "$CORE/features/mesh_ai_bridge.py" "$EDGE_OPT/features/mesh_ai_bridge.py"
chown -R "$EDGE_USER":"$EDGE_USER" "$EDGE_OPT/state/mesh-outbox"

# A serial radio needs dialout group access for the node user (usb mode).
if [ "$(cfg mesh.bridge_mode mqtt)" != "mqtt" ]; then
  usermod -aG dialout "$EDGE_USER" 2>/dev/null || true
fi

step "Creating systemd service"
cat >/etc/systemd/system/edge-mesh-ai.service <<EOF
[Unit]
Description=Edge AI mesh bridge (Meshtastic <-> local SLM)
After=network-online.target mosquitto.service ollama.service
Wants=network-online.target

[Service]
Type=simple
User=$EDGE_USER
Environment=NODE_CONFIG=$NODE_CONFIG
Environment=STATE_DIR=$EDGE_OPT/state
Environment=PYTHONUNBUFFERED=1
ExecStart=/usr/bin/python3 -u $EDGE_OPT/features/mesh_ai_bridge.py
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable edge-mesh-ai
# restart (not just enable --now) so re-provisions reliably pick up new code,
# config (e.g. mqtt->usb), and group changes (dialout for serial access).
systemctl restart edge-mesh-ai
sleep 2
systemctl --no-pager --full status edge-mesh-ai | head -n 12 || true

cat <<EONOTE

  ---------------------------------------------------------------
  Mesh-AI bridge running in '$(cfg mesh.bridge_mode mqtt)' mode.

  Try it: from any Meshtastic device on channel "$(cfg mesh.channel_name edgeai)" send:
      ai: what's the weather model for tonight?
  The Pi answers using $(cfg slm.default_model qwen2.5:3b).

  MQTT mode needs your Meshtastic devices to uplink to this Pi:
      meshtastic --set mqtt.address $(cfg node.id