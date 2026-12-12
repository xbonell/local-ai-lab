#!/usr/bin/env bash
# Translate project-level settings into llama-server flags (verified against
# llama.cpp v1.1.1 `llama-server --help`).
set -euo pipefail

if [[ $# -gt 0 ]]; then exec "$@"; fi

: "${LLAMACPP_MODEL:?LLAMACPP_MODEL not set}"
model="/models/${LLAMACPP_MODEL#/models/}"
[[ -f "$model" ]] || { echo "FATAL: model not found: $model — run: make download MODEL=<gguf id>" >&2; exit 1; }
[[ -r /run/secrets/api_key && -s /run/secrets/api_key ]] || { echo "FATAL: LOCAL_API_KEY is empty. Run scripts/setup.sh." >&2; exit 1; }

args=(
  --model "$model"
  --host 0.0.0.0 --port 8080
  --api-key-file /run/secrets/api_key
  --alias "$(basename "${LLAMACPP_MODEL%%-0000*}" .gguf)"
  --ctx-size "${CONTEXT_SIZE:-4096}"
  --parallel "${MAX_CONCURRENT_REQUESTS:-1}"
  --threads "${LLAMACPP_CPU_THREADS:-6}"
  --flash-attn on
  --cache-type-k "${LLAMACPP_CACHE_TYPE:-q8_0}"
  --cache-type-v "${LLAMACPP_CACHE_TYPE:-q8_0}"
  --jinja
  --webui
  --metrics
)
# Unset -> llama.cpp's --fit (default on) sizes GPU layers / MoE placement to
# leave --fit-target MiB free (default 1024). Set them to pin values.
[[ -n "${LLAMACPP_GPU_LAYERS:-}" ]] && args+=(--n-gpu-layers "$LLAMACPP_GPU_LAYERS")
[[ -n "${LLAMACPP_N_CPU_MOE:-}" ]] && args+=(--n-cpu-moe "$LLAMACPP_N_CPU_MOE")
# shellcheck disable=SC2206
[[ -n "${LLAMACPP_EXTRA_ARGS:-}" ]] && args+=($LLAMACPP_EXTRA_ARGS)

echo "exec: llama-server ${args[*]}"
exec /app/llama-server "${args[@]}"
