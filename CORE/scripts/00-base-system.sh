#!/usr/bin/env bash
# CORE/scripts/00-base-system.sh
# Base system prep for an edge node: updates, core tools, dirs, light hardening.
source "$(dirname "$0")/lib/common.sh"
require_root

step "Base system: update + core packages"
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get upgrade -y

apt_install \
  ca-certificates curl wget git jq unzip rsync \
  htop tmux vim nano \
  python3 python3-pip python3-venv \
  build-essential cmake pkg-config \
  ufw avahi-daemon

# yq for reading node.yaml (mikefarah build, single static binary)
if ! command -v yq >/dev/null 2>&1; then
  step "Installing yq (YAML reader)"
  YQ_ARCH="arm64"
  wget -qO /usr/local/bin/yq \
    "https://github.com/mikefarah/yq/releases/latest/download/yq_linux_${YQ_ARCH}"
  chmod +x /usr/local/bin/yq
  ok "yq installed"
fi

step "Creating edge-ai directories"
mkdir -p "$EDGE_ETC" "$EDGE_OPT" \
         "$EDGE_OPT/state" "$EDGE_OPT/learnings" "$EDGE_OPT/logs"
chown -R "$EDGE_USER":"$EDGE_USER" "$EDGE_OPT"

step "mDNS hostname (reach the node at <id>.local)"
NODE_ID="$(cfg node.id "$(hostname)")"
if [ "$NODE_ID" != "$(hostname)" ]; then
  hostnamectl set-hostname "$NODE_ID"
  ensure_line "127.0.1.1 ${NODE_ID}" /etc/hosts
  ok "hostname set to ${NODE_ID} (reachable as ${NODE_ID}.local)"
fi
systemctl enable --now avahi-daemon

step "Light firewall (allow ssh, dashboard, mqtt, ollama-on-lan off by default)"
ufw allow OpenSSH                       >/dev/null 2>&1 || ufw allow 22/tcp
ufw allow "$(cfg dashboard.port 8080)/tcp"
ufw allow "$(cfg fleet.broker_port 1883)/tcp"
yes | ufw enable >/dev/null 2>&1 || true
ok "ufw enabled"

step "Performance: keep the Pi 5 cool & responsive"
# zram swap helps when juggling models + services on 8GB.
if ! command -v zramctl >/dev/null 2>&1; then apt_install util-linux; fi
apt_install systemd-zram-generator || true
cat >/etc/systemd/zram-generator.conf <<'EOF'
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
EOF

ok "Base system ready."
