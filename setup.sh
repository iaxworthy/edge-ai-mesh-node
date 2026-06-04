#!/usr/bin/env bash
# setup.sh — Edge AI Mesh Node installer.
# Run this ON THE RASPBERRY PI after copying/cloning this repo onto it.
# Installs the CORE engine to /opt/edge-ai and provisions the node from
# ./node.yaml (edit node.yaml first — at minimum set mesh.region).
#
#   chmod +x setup.sh
#   sudo ./setup.sh
#
# Idempotent: safe to re-run after editing node.yaml.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo:  sudo ./setup.sh"; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
[ -d "$HERE/CORE" ]      || { echo "CORE/ not found next to setup.sh";   exit 1; }
[ -f "$HERE/node.yaml" ] || { echo "node.yaml not found next to setup.sh"; exit 1; }

echo "==> Installing CORE to /opt/edge-ai/CORE"
mkdir -p /opt/edge-ai
rm -rf /opt/edge-ai/CORE          # clean re-copy; avoids nesting on re-run
cp -r "$HERE/CORE" /opt/edge-ai/CORE
chmod +x /opt/edge-ai/CORE/scripts/*.sh

echo "==> Provisioning node from node.yaml"
/opt/edge-ai/CORE/scripts/provision.sh "$HERE/node.yaml"

echo
echo "Done. Dashboard: http://$(hostname).local:8080/"
echo "If SPI/I2C were just enabled for a LoRa HAT, reboot now: sudo reboot"
