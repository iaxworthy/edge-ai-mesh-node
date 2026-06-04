#!/usr/bin/env bash
# CORE/scripts/lib/common.sh
# Shared helpers sourced by every install/provision script.
# Keep this file POSIX-bash friendly (Raspberry Pi OS Bookworm ships bash 5).

set -euo pipefail

# ---- Pretty logging -------------------------------------------------------
_c_reset='\033[0m'; _c_blue='\033[1;34m'; _c_green='\033[1;32m'
_c_yellow='\033[1;33m'; _c_red='\033[1;31m'; _c_dim='\033[2m'

log()   { echo -e "${_c_blue}[*]${_c_reset} $*"; }
ok()    { echo -e "${_c_green}[+]${_c_reset} $*"; }
warn()  { echo -e "${_c_yellow}[!]${_c_reset} $*" >&2; }
err()   { echo -e "${_c_red}[x]${_c_reset} $*" >&2; }
die()   { err "$*"; exit 1; }
step()  { echo -e "\n${_c_blue}==>${_c_reset} ${_c_dim}$*${_c_reset}"; }

# ---- Guards ---------------------------------------------------------------
require_root() {
  [ "$(id -u)" -eq 0 ] || die "Run this as root (use: sudo $0)."
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Missing required command: $1"
}

is_pi() {
  grep -qi 'raspberry pi' /proc/device-tree/model 2>/dev/null
}

pi_model() {
  tr -d '\0' < /proc/device-tree/model 2>/dev/null || echo "unknown"
}

# ---- Idempotency helpers --------------------------------------------------
# Append a line to a file only if it is not already present.
ensure_line() {
  local line="$1" file="$2"
  grep -qxF "$line" "$file" 2>/dev/null || echo "$line" >> "$file"
}

apt_install() {
  log "apt install: $*"
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@"
}

# ---- Node config (YAML) ---------------------------------------------------
# We avoid heavy YAML deps. yq is installed by 00-base-system.sh; if missing
# we fall back to a tiny grep-based reader for flat "key: value" pairs.
NODE_CONFIG="${NODE_CONFIG:-/etc/edge-ai/node.yaml}"

cfg() {
  # cfg <dotted.key> [default]
  local key="$1" def="${2:-}"
  if command -v yq >/dev/null 2>&1 && [ -f "$NODE_CONFIG" ]; then
    local v; v="$(yq -r ".${key} // \"\"" "$NODE_CONFIG" 2>/dev/null || true)"
    [ -n "$v" ] && { echo "$v"; return; }
  fi
  echo "$def"
}

# Ensure yq (mikefarah) is installed. The cfg() reader needs it, and it must
# exist BEFORE module gating in provision.sh -- otherwise every module reads as
# disabled and nothing installs. Safe to call early; it's a single static binary.
ensure_yq() {
  command -v yq >/dev/null 2>&1 && return 0
  local arch