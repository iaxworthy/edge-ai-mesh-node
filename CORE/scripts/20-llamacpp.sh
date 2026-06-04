#!/usr/bin/env bash
# CORE/scripts/20-llamacpp.sh
# Build llama.cpp from source (ARM64 NEON) for maximum control over quant/perf.
source "$(dirname "$0")/lib/common.sh"
require_root

LLAMA_DIR="$EDGE_OPT/llama.cpp"

step "Cloning / updating llama.cpp"
if [ -d "$LLAMA_DIR/.git" ]; then
  sudo -u "$EDGE_USER" git -C "$LLAMA_DIR" pull --ff-only || warn "git pull failed"
else
  sudo -u "$EDGE_USER" git clone --depth 1 \
    https://github.com/ggerganov/llama.cpp "$LLAMA_DIR"
fi

step "Building (this takes a few minutes on a Pi 5)"
sudo -u "$EDGE_USER" bash -c "
  cd '$LLAMA_DIR' &&
  cmake -B build -DCMAKE_BUILD_TYPE=Release -DGGML_NATIVE=ON &&
  cmake --build build --config Release -j\$(nproc)
"

# Symlink the main binaries onto PATH.
for bin in llama-cli llama-server llama-bench; do
  if [ -f "$LLAMA_DIR/build/bin/$bin" ]; then
    ln -sf "$LLAMA_DIR/build/bin/$bin" "/usr/local/bin/$bin"
  fi
done

step "Optional: fetch a GGUF model from node.yaml"
GGUF_URL="$(cfg slm.llamacpp_gguf_url "")"
if [ -n "$GGUF_URL" ]; then
  mkdir -p "$EDGE_OPT/models"
  fname="$(basename "$GGUF_URL")"
  log "Downloading $fname"
  sudo -u "$EDGE_USER" wget -qO "$EDGE_OPT/models/$fname" "$GGUF_URL" \
    && ok "Saved to $EDGE_OPT/models/$fname"
else
  warn "No slm.llamacpp_gguf_url set; skipping model download."
  log  "Grab GGUFs from huggingface, e.g. a Qwen2.5-3B-Instruct Q4_K_M."
fi

ok "llama.cpp ready. Bench:  llama-bench -m <model.gguf>"
ok "Serve  :  llama-server -m <model.gguf> --host 0.0.0.0 --port 8081"
