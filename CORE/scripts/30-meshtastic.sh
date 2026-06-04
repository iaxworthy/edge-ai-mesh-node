#!/usr/bin/env bash
# CORE/scripts/30-meshtastic.sh
# Install Meshtastic: the native Linux daemon (meshtasticd, for a LoRa HAT)
# AND the Python CLI (to drive a USB-connected node). Configure shared channel.
source "$(dirname "$0")/lib/common.sh"
require_root

step "Installing Meshtastic Python CLI"
# pipx keeps it isolated; falls back to pip --break-system-packages on Bookworm.
apt_install pipx
sudo -u "$EDGE_USER" pipx install "meshtastic" 2>/dev/null \
  || pip3 install --break-system-packages meshtastic
sudo -u "$EDGE_USER" pipx ensurepath 2>/dev/null || true

step "Installing meshtasticd (native daemon for LoRa HATs)"
# Official packages are published via the openSUSE Build Service repo.
KEYRING=/etc/apt/keyrings/meshtastic.gpg
mkdir -p /etc/apt/keyrings
if [ ! -f "$KEYRING" ]; then
  curl -fsSL "https://download.opensuse.org/repositories/network:/Meshtastic:/beta/Debian_12/Release.key" \
    | gpg --dearmor -o "$KEYRING" 2>/dev/null \
    || warn "Could not fetch Meshtastic repo key (HAT daemon optional; CLI still works)."
fi
if [ -f "$KEYRING" ]; then
  echo "deb [signed-by=$KEYRING] https://download.opensuse.org/repositories/network:/Meshtastic:/beta/Debian_12/ /" \
    > /etc/apt/sources.list.d/meshtastic.list
  apt-get update -y || true
  apt_install meshtasticd || warn "meshtasticd not installed (no HAT? CLI is enough)."
fi

# Enable SPI/I2C for LoRa HATs on the Pi 5.
step "Enabling SPI/I2C for LoRa HATs"
CONFIG_TXT="/boot/firmware/config.txt"
[ -f "$CONFIG_TXT" ] || CONFIG_TXT="/boot/config.txt"
if [ -f "$CONFIG_TXT" ]; then
  ensure_line "dtparam=spi=on" "$CONFIG_TXT"
  ensure_line "dtparam=i2c_arm=on" "$CONFIG_TXT"
fi

cat <<EONOTE

  ---------------------------------------------------------------
  Meshtastic next steps (need the physical LoRa device attached):

  USB-connected node (set region + shared channel):
    meshtastic --set lora.region $(cfg mesh.region US)
    meshtastic --ch-set name "$(cfg mesh.channel_name edgeai)" --ch-index 0
    meshtastic --set device.role $(cfg mesh.role CLIENT)

  Bridge mesh <-> MQTT (gateway nodes only):
    meshtastic --set mqtt.enabled true
    meshtastic --set mqtt.address $(cfg fleet.broker_host localhost)
    meshtastic --ch-set uplink_enabled true --ch-index 0
    meshtastic --ch-set downlink_enabled true --ch-index 0

  HAT users: 'sudo systemctl enable --now meshtasticd' then use the CLI
  with  'meshtastic --host localhost'.
  ---------------------------------------------------------------

EONOTE
ok "Meshtastic tooling installed."
