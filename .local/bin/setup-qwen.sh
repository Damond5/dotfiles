#!/usr/bin/env bash
# Local LLM: Qwen4-35B-A3B via upstream llama.cpp (Vulkan) for OpenCode.
# Idempotent - safe to re-run. Skips pull/configure/build when the binary
# exists and upstream is unchanged. Called from ~/install.sh, or standalone.
# Pass --force (or -f) to rebuild and re-check the model download.
set -u
FORCE=false
if [[ "${1:-}" == "--force" || "${1:-}" == "-f" ]]; then
  FORCE=true
fi
BINARY="$HOME/llama.cpp/build/bin/llama-server"
MODEL_DIR="$HOME/models/qwen"
MODEL_FILE="$MODEL_DIR/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf"
MODEL_FILE2="$MODEL_DIR/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf"
MMPROJ_FILE="$MODEL_DIR/mmproj-BF16.gguf"
paru -S --needed --noconfirm python-huggingface-hub vulkan-headers shaderc spirv-headers cmake ninja
# XET-backed repos (32GB Qwen4) 429 without auth. Fail fast with login hint.
if ! hf auth whoami &>/dev/null; then
  echo "HuggingFace login required (else 429 on XET). Run: hf auth login  # token: huggingface.co/settings/tokens" >&2
  hf auth login
fi
NEED_BUILD=false
if [[ $FORCE == true ]]; then
  if [ -d ~/llama.cpp ]; then
    git -C ~/llama.cpp pull --ff-only || true
  else
    git clone --depth 1 https://github.com/ggml-org/llama.cpp ~/llama.cpp
  fi
  NEED_BUILD=true
elif [ ! -d ~/llama.cpp ]; then
  git clone --depth 1 https://github.com/ggml-org/llama.cpp ~/llama.cpp
  NEED_BUILD=true
elif [[ ! -x $BINARY || ! -f ~/llama.cpp/build/CMakeCache.txt ]]; then
  git -C ~/llama.cpp pull --ff-only || true
  NEED_BUILD=true
elif git -C ~/llama.cpp fetch --quiet 2>/dev/null; then
  LOCAL_REV=$(git -C ~/llama.cpp rev-parse HEAD)
  REMOTE_REV=$(git -C ~/llama.cpp rev-parse '@{u}' 2>/dev/null || echo "$LOCAL_REV")
  if [[ $LOCAL_REV != "$REMOTE_REV" ]]; then
    git -C ~/llama.cpp pull --ff-only || true
    NEED_BUILD=true
  else
    echo "llama.cpp up to date, skipping rebuild"
  fi
else
  echo "Could not fetch llama.cpp upstream, skipping rebuild check" >&2
fi
if [[ $NEED_BUILD == true ]]; then
  # GGML_CCACHE=OFF: a cached ccache path goes stale on rebuild (Error 127) if ccache is ever uninstalled.
  cmake -S ~/llama.cpp -B ~/llama.cpp/build -DGGML_VULKAN=ON -DGGML_HIP=OFF -DGGML_CUDA=OFF -DGGML_CCACHE=OFF -DCMAKE_BUILD_TYPE=Release
  cmake --build ~/llama.cpp/build --config Release -j "$(nproc)" --target llama-server
fi
mkdir -p "$MODEL_DIR"
if [[ $FORCE == true || ! -f $MODEL_FILE || ! -f $MODEL_FILE2 ]]; then
  hf download unsloth/Qwen4-35B-A3B-GGUF --include "UD-IQ4_XS/*" --local-dir "$MODEL_DIR"
else
  echo "model present, skipping download"
fi
if [[ $FORCE == true || ! -f $MMPROJ_FILE ]]; then
  hf download unsloth/Qwen4-35B-A3B-GGUF mmproj-BF16.gguf --local-dir "$MODEL_DIR"
else
  echo "mmproj present, skipping download"
fi
cat > ~/.local/bin/serve-qwen.sh <<'EOF'
#!/bin/bash
exec $HOME/llama.cpp/build/bin/llama-server \
  -m $HOME/models/qwen/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf \
  --mmproj $HOME/models/qwen/mmproj-BF16.gguf \
  --alias qwen-35b --host 127.0.0.1 --port 8081 -ngl 999 -c 131072 \
  --cache-type-k q8_0 --cache-type-v q8_0 --parallel 1 \
  --load-mode mmap --lazy-mode on -ot per_layer_token_embd=CPU \
  --spec-type draft-mtp --spec-draft-n-max 2 -fa on --jinja --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0.0
EOF
chmod +x ~/.local/bin/serve-qwen.sh
cat > ~/stop-llms.sh <<'EOF'
#!/bin/bash
# Stop local LLM servers to free VRAM/RAM (e.g. before gaming).
systemctl --user stop serve-qwen.service serve-inkling.service 2>/dev/null
echo "qwen:    $(systemctl --user is-active serve-qwen.service)"
echo "inkling: $(systemctl --user is-active serve-inkling.service)"
EOF
chmod +x ~/stop-llms.sh
mkdir -p ~/.config/systemd/user
cat > ~/.config/systemd/user/serve-qwen.service <<'EOF'
[Unit]
Description=Qwen llama-server (Vulkan)
After=network.target
Conflicts=serve-inkling.service
[Service]
ExecStart=%h/.local/bin/serve-qwen.sh
Restart=on-failure
[Install]
WantedBy=default.target
EOF
# Retire versioned predecessor (only after new artifacts exist).
if [[ -f $MODEL_FILE && -f $MODEL_FILE2 && -f $MMPROJ_FILE ]]; then
  systemctl --user stop serve-qwen36.service 2>/dev/null || true
  systemctl --user disable serve-qwen36.service 2>/dev/null || true
  rm -f ~/.config/systemd/user/serve-qwen36.service ~/.local/bin/serve-qwen36.sh
  rm -rf ~/models/qwen36
else
  echo "new Qwen4 artifacts missing, keeping qwen36 predecessor" >&2
  exit 1
fi
sudo loginctl enable-linger "$USER" 2>/dev/null || true # silent no-op on non-interactive re-runs (install.sh has sudo keepalive)
systemctl --user daemon-reload
# Not enabled: the local-llm opencode plugin starts it on first prompt.
python3 - <<'EOF'
import datetime, json, os, shutil
p = os.path.expanduser('~/.config/opencode/opencode.json')
try:
    cfg = json.load(open(p)) if os.path.exists(p) else {"$schema": "https://opencode.ai/config.json"}
except json.JSONDecodeError:
    bak = p + ".bak-" + datetime.datetime.now().strftime("%Y%m%d%H%M%S")
    shutil.copy(p, bak)
    print(f"{p} is corrupt, backed up to {bak}, starting fresh")
    cfg = {"$schema": "https://opencode.ai/config.json"}
models = cfg.setdefault("providers", {}).setdefault("llamacpp", {
  "name": "llama.cpp local",
  "package": "aisdk:@ai-sdk/openai-compatible",
  "settings": {"baseURL": "http://127.0.0.1:8081/v1"},
  "models": {}}).setdefault("models", {})
models.pop("qwen3.6-35b", None)
models["qwen-35b"] = {"name": "Qwen4-35B-A3B UD-IQ4_XS",
    "limit": {"context": 131072, "output": 16384}}
json.dump(cfg, open(p, 'w'), indent=2)
EOF
