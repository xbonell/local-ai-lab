#!/usr/bin/env bash
# Translate project-level settings into `lamq serve` flags.
# Serves the pinned snapshot from the local HF cache (downloaded by
# `make download`), so no network access is needed at runtime.
set -euo pipefail

# Diagnostic passthrough: `docker compose run --rm lamq <cmd>`
if [[ $# -gt 0 ]]; then exec "$@"; fi

if [[ -r /run/secrets/api_key ]]; then
  LAMQ_API_KEY="$(tr -d '\r\n' < /run/secrets/api_key)"
  export LAMQ_API_KEY
fi
if [[ -z "${LAMQ_API_KEY:-}" ]]; then
  echo "FATAL: LOCAL_API_KEY is empty. lamq serve refuses non-loopback binding without a key. Run scripts/setup.sh." >&2
  exit 1
fi

: "${LAMQ_MODEL:?LAMQ_MODEL not set}"
model_src="$LAMQ_MODEL"
if [[ -n "${LAMQ_MODEL_REVISION:-}" && "$LAMQ_MODEL" == */* && ! -d "$LAMQ_MODEL" ]]; then
  snap="$HF_HOME/hub/models--${LAMQ_MODEL//\//--}/snapshots/${LAMQ_MODEL_REVISION}"
  if [[ ! -f "$snap/manifest.json" ]]; then
    echo "FATAL: pinned snapshot not found: $snap" >&2
    echo "Run: make download MODEL=<id from config/models.yaml>" >&2
    exit 1
  fi
  model_src="$snap"
fi

args=(serve "$model_src"
  --device cuda
  --host 0.0.0.0
  --port 8080
  --model-id "$(basename "$LAMQ_MODEL")"
  --context "${CONTEXT_SIZE:-4096}"
  --reasoning-effort "${LAMQ_REASONING_EFFORT:-medium}"
  --ui)
[[ -n "${LAMQ_ROUTER_MODE:-}" ]] && args+=(--router-mode "$LAMQ_ROUTER_MODE")
[[ -n "${LAMQ_GLOBAL_KV:-}" ]] && args+=(--global-kv "$LAMQ_GLOBAL_KV")
# shellcheck disable=SC2206
[[ -n "${LAMQ_EXTRA_ARGS:-}" ]] && args+=($LAMQ_EXTRA_ARGS)

echo "lamq ref: $(cat /opt/lamq-ref) | model: $LAMQ_MODEL@${LAMQ_MODEL_REVISION:-unpinned}"
echo "exec: lamq ${args[*]}"
exec lamq "${args[@]}"
