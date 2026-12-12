# shellcheck shell=bash
# Shared helpers for local-ai-lab scripts. Source, don't execute.
set -euo pipefail
export LC_NUMERIC=C LC_ALL=C.UTF-8

LAB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$LAB_ROOT"
PROJECT=local-ai-lab
ENGINES=(lamq llamacpp)

c_red=$'\e[31m'; c_grn=$'\e[32m'; c_yel=$'\e[33m'; c_dim=$'\e[2m'; c_off=$'\e[0m'
info() { printf '%s\n' "$*"; }
ok()   { printf '%s✔%s %s\n' "$c_grn" "$c_off" "$*"; }
warn() { printf '%s!%s %s\n' "$c_yel" "$c_off" "$*" >&2; }
fail() { printf '%s✘%s %s\n' "$c_red" "$c_off" "$*" >&2; }
die()  { fail "$*"; exit 1; }

confirm() { # confirm "question" -> 0 on y/yes
  local reply
  [[ "${ASSUME_YES:-0}" == 1 ]] && return 0
  read -r -p "$1 [y/N] " reply </dev/tty || return 1
  [[ "$reply" =~ ^([yY]|yes)$ ]]
}

load_env() {
  [[ -f .env ]] || die ".env missing — run: make setup"
  set -a; # shellcheck disable=SC1091
  source .env; set +a
  sync_secret
}

# Keep secrets/api_key (compose file secret) in step with LOCAL_API_KEY.
sync_secret() {
  [[ -n "${LOCAL_API_KEY:-}" ]] || return 0
  mkdir -p secrets && chmod 700 secrets
  if [[ ! -f secrets/api_key ]] || [[ "$(cat secrets/api_key)" != "$LOCAL_API_KEY" ]]; then
    (umask 077; printf '%s' "$LOCAL_API_KEY" > secrets/api_key)
  fi
}

# Compose wrapper; adds the bind-mount override when MODEL_STORAGE_PATH is set.
compose() {
  local files=(-f compose.yaml)
  if [[ -n "${MODEL_STORAGE_PATH:-}" ]]; then files+=(-f compose.storage.yaml); fi
  docker compose "${files[@]}" "$@"
}

valid_engine() {
  local e
  for e in "${ENGINES[@]}"; do [[ "$1" == "$e" ]] && return 0; done
  die "unknown ENGINE '$1' (expected: ${ENGINES[*]})"
}

running_engine() { # prints the running engine service, if any
  compose --profile lamq --profile llamacpp ps --status running --format '{{.Service}}' 2>/dev/null | grep -E '^(lamq|llamacpp)$' || true
}

# GPU compute processes that are not ours (graphics-only desktop apps excluded).
foreign_gpu_compute_mib() {
  nvidia-smi --query-compute-apps=pid,used_memory --format=csv,noheader,nounits 2>/dev/null \
    | awk -F', *' '{s+=$2} END {print s+0}'
}

gpu_free_mib() { nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits | head -1 | tr -d ' '; }

wait_healthy() { # wait_healthy service timeout_s
  local svc=$1 timeout=${2:-900} t=0 cid state
  cid=$(compose ps -q "$svc")
  [[ -n "$cid" ]] || die "$svc container not found"
  while (( t < timeout )); do
    state=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$cid" 2>/dev/null || echo gone)
    case "$state" in
      healthy) ok "$svc healthy after ${t}s"; return 0 ;;
      unhealthy|exited|dead|gone) fail "$svc is $state"; compose logs --tail 60 "$svc" >&2; return 1 ;;
    esac
    (( t % 30 == 0 )) && info "${c_dim}… $svc $state (${t}s, VRAM free $(gpu_free_mib) MiB)${c_off}"
    sleep 5; t=$((t + 5))
  done
  fail "$svc not healthy after ${timeout}s"; return 1
}

api_url() { echo "http://${API_HOST_CLIENT:-127.0.0.1}:${API_PORT:-18080}"; }
