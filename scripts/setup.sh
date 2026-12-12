#!/usr/bin/env bash
# Idempotent setup. Safe to re-run: never overwrites .env, never re-downloads
# complete files, never touches other Docker projects.
#   scripts/setup.sh [lamq|llamacpp]
source "$(dirname "$0")/lib.sh"
ENGINE_ARG="${1:-}"

info "== 1-3. host prerequisites"
command -v docker >/dev/null || die "docker not installed"
docker compose version >/dev/null || die "docker compose plugin missing"
nvidia-smi -L >/dev/null || die "NVIDIA driver not working (nvidia-smi failed)"
ok "docker $(docker version -f '{{.Server.Version}}'), compose $(docker compose version --short), driver $(nvidia-smi --query-gpu=driver_version --format=csv,noheader)"

# 4. Host changes (only with approval). CDI mode: no daemon.json edit, no Docker restart.
if ! command -v nvidia-ctk >/dev/null; then
  warn "nvidia-container-toolkit is missing. Proposed host change:"
  info "   sudo pacman -S --needed nvidia-container-toolkit"
  info "   Impact: installs nvidia-container-toolkit + libnvidia-container (extra repo)."
  info "   Docker config and running containers are NOT touched."
  confirm "Install it now?" || die "cannot continue without GPU access for containers"
  sudo pacman -S --needed nvidia-container-toolkit
fi
if [[ ! -s /etc/cdi/nvidia.yaml ]]; then
  warn "CDI spec missing. Proposed host change:"
  info "   sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml"
  info "   Impact: writes one file that Docker reads on each container start; no restart."
  confirm "Generate it now?" || die "cannot continue without CDI spec"
  sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml
fi
if systemctl list-unit-files 'nvidia-cdi-refresh.path' --no-legend 2>/dev/null | grep -q .; then
  systemctl is-enabled --quiet nvidia-cdi-refresh.path 2>/dev/null \
    || { info "   optional: sudo systemctl enable --now nvidia-cdi-refresh.path (regenerates CDI spec after driver updates)"; }
fi

info "== 5. Docker GPU access"
docker run --rm --device nvidia.com/gpu=all ubuntu:24.04 nvidia-smi -L || die "GPU not visible inside containers"
ok "GPU visible inside containers"

info "== 6-7. configuration"
if [[ ! -f .env ]]; then
  cp .env.example .env; chmod 600 .env; ok "created .env from .env.example"
else ok ".env exists (kept)"; fi
if ! grep -qE '^LOCAL_API_KEY=.+' .env; then
  key=$(openssl rand -hex 32)
  sed -i "s/^LOCAL_API_KEY=.*/LOCAL_API_KEY=${key}/" .env; unset key
  ok "generated LOCAL_API_KEY (stored in .env only)"
fi
chmod 600 .env
load_env
ENGINE="${ENGINE_ARG:-$ENGINE}"; valid_engine "$ENGINE"

info "== 8. images"
"$LAB_ROOT/scripts/build.sh" tools
"$LAB_ROOT/scripts/build.sh" "$ENGINE"

info "== 9. model"
if [[ "$ENGINE" == lamq ]]; then
  model_id=$(awk -v r="$LAMQ_MODEL" '/^  [a-z0-9.-]+:$/{id=$1} $1=="repo:" && $2==r {sub(":","",id); print id; exit}' config/models.yaml)
else
  model_id=$(awk -v f="${LLAMACPP_MODEL#*GGUF/}" '/^  [a-z0-9.-]+:$/{id=$1} $1=="first_shard:" && $2==f {sub(":","",id); print id; exit}' config/models.yaml)
fi
[[ -n "$model_id" ]] || die "configured model not found in config/models.yaml"
"$LAB_ROOT/scripts/download-model.sh" "$model_id"

info "== 10-11. start + smoke tests"
"$LAB_ROOT/scripts/start.sh" "$ENGINE"
"$LAB_ROOT/tests/smoke/smoke.sh"

info "== 12. done"
ok "OpenAI API:    $(api_url)/v1"
ok "Anthropic API: $(api_url)/v1/messages"
ok "Web UI:        $(api_url)/"
info "Key: grep LOCAL_API_KEY .env   |   optional hostname: make portless"
