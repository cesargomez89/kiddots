# function agent-serve() {
#   local model="unsloth/gemma-4-12B-it-qat-GGUF:UD-Q4_K_XL"
#   local port="${1:-8082}"
#
#   # The MTP drafter (mtp-gemma-4-12B-it.gguf) lives in the same repo and
#   # should auto-download with -hf. If not, download it and pass
#   # --model-draft <path>. Tune --spec-draft-n-max between 1 and 6.
#   llama-server \
#     -hf "$model" \
#     --port "$port" \
#     -fitt 700 \
#     -c 131072 \
#     -n 16384 \
#     -fa on \
#     -np 1 \
#     -ctk q8_0 \
#     -ctv q8_0 \
#     -ctkd q8_0 \
#     -ctvd q8_0 \
#     -ctxcp 64 \
#     -b 2048 \
#     -ub 2048 \
#     -lm none \
#     --no-mmproj \
#     --spec-type draft-mtp \
#     --spec-draft-n-max 4 \
#     --spec-draft-p-min 0.7 \
#     --reasoning on \
#     --chat-template-kwargs '{"enable_thinking": true}' \
#     --temp 1.0 \
#     --top-p 0.95 \
#     --top-k 64
# }

# Runs Unsloth's prebuilt llama-server. On NixOS the generic Linux binary cannot
# start without nix-ld, so fall back to the Nix glibc loader. ggml finds its
# backend .so files next to the loader unless we run from the bin directory.
# Cleaner fix: enable programs.nix-ld in dotflakes, then the fallback is unused.
function _unsloth_llama_server() {
  local server="${UNSLOTH_LLAMA_SERVER:-$HOME/.unsloth/llama.cpp/build/bin/llama-server}"
  local bin="${server:h}"

  if "$server" --version >/dev/null 2>&1; then
    (cd "$bin" && "$server" "$@")
    return
  fi

  local glibc gcclib
  glibc="$(nix eval --raw nixpkgs#glibc.outPath)" || return 1
  gcclib="$(nix eval --raw nixpkgs#stdenv.cc.cc.lib.outPath)" || return 1
  (cd "$bin" && "$glibc/lib/ld-linux-x86-64.so.2" \
    --library-path "$bin:$gcclib/lib:$glibc/lib:/run/opengl-driver/lib" \
    "$server" "$@")
}

# Inkling 2 Mini (26B MoE, 5.4B active) from the local HF cache.
# Cached quant is UD-IQ3_XXS; the docs recommend UD-Q4_K_XL. To switch, change
# the tag below (it downloads on first run, drop --offline for that).
# Sampling follows https://unsloth.ai/docs/models/inkling-2-mini
# Optional speedup: download dspark-Inkling-2-Mini-Q8_0.gguf and add
#   --model-draft <path> --spec-type draft-dspark --spec-draft-n-max 2 --n-gpu-layers-draft 99
# -ub 512 suits the Vulkan build (fastest: ~1300 tok/s prompt, 2 GB VRAM free;
# 2048 slows generation). The ROCm build aborts in launch_mm_ids_counting_sort
# at -ub 512 or more on long prompts (RX 9070 XT): use 256 if you switch back.
# Vulkan needs libvulkan.so.1 (nix-ld libraries in dotflakes), else it runs on CPU.
function _agent_serve_inkling() {
  local ctx="$1"
  local port="${2:-8082}"
  local model="unsloth/Inkling-2-Mini-GGUF:UD-IQ3_XXS"

  _unsloth_llama_server \
    -hf "$model" \
    --offline \
    --alias inkling-2-mini \
    --port "$port" \
    -fitt 1024 \
    -c "$ctx" \
    -n 16384 \
    -fa on \
    -np 1 \
    -ctk q8_0 \
    -ctv q8_0 \
    -ctxcp 64 \
    -b 2048 \
    -ub 512 \
    -lm none \
    --no-mmproj \
    --temp 1.0 \
    --top-p 1.0 \
    --top-k 0 \
    --min-p 0.0
}

# Usage: agent-serve [64k|128k|<N>k] [port]   (default: 64k, port 8082)
# 64k leaves ~1.4 GB VRAM free on a 16 GB RX 9070 XT; 128k leaves ~330 MiB.
function agent-serve() {
  local ctx=65536
  if [[ "$1" =~ '^([0-9]+)k$' ]]; then
    ctx=$(( match[1] * 1024 ))
    shift
  fi
  _agent_serve_inkling "$ctx" "$@"
}

function agent-serve-64k() { agent-serve 64k "$@" }

function agent-serve-128k() { agent-serve 128k "$@" }
