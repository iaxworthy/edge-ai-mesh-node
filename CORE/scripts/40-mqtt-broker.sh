#!/usr/bin/env bash
# CORE/scripts/40-mqtt-broker.sh
# Mosquitto MQTT broker = the fleet coordination backbone.
# WiFi/IP nodes pub/sub directly; Meshtastic gateways bridge LoRa <-> MQTT here.
source "$(dirname "$0")/lib/common.sh"
require_root

step "Installing Mosquitto MQTT broker + clients"
apt_install mosquitto mosquitto-clients

step "Configuring broker"
mkdir -p /etc/mosquitto/conf.d
cat >/etc/mosquitto/conf.d/edge-ai.conf <<EOF
# edge-ai fleet broker
listener $(cfg fleet.broker_port 1883)
# WebSocket listener so the browser dashboard can subscribe directly.
listener 9001
protocol websockets

# For a private LAN/mesh fleet we start open; lock down later with a passwd
# file (mosquitto_passwd) and 'allow_anonymous false'.
allow_anonymous true

# NOTE: persistence + persistence_location are already set by Debian's default
# /etc/mosquitto/mosquitto.conf. Re-declaring persistence_location here is a
# FATAL "Duplicate persistence_location" error in mosquitto 2.0, so we don't.
autosave_interval 60
EOF

systemctl enable --now mosquitto
systemctl restart mosquitto
sleep 1

NS="$(cfg fleet.namespace fleet/edgeai)"
PORT="$(cfg fleet.broker_port 1883)"
step "Smoke test"
mosquitto_pub -h localhost -p "$PORT" -t "$NS/_selftest" -m "ok" \
  && ok "Broker accepting messages on :$PORT (websockets on :9001)"

cat <<EONOTE

  Topic schema (namespace: $NS):
    $NS/nodes/<id>/heartbeat    retained presence + telemetry (JSON)
    $NS/nodes/<id>/telemetry    cpu/mem/temp stream
    $NS/learnings/<topic>       shared findings any node can publish
    $NS/plans/<name>            coordinated tasks/plans
    $NS/commands/all            broadcast command to every node
    $NS/commands/<id>      