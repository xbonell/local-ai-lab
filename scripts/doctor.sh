#!/usr/bin/env bash
# Health check of host GPU/container plumbing and project state. Read-only
# except for running throwaway test containers (--rm).
source "$(dirname "$0")/lib.sh"
rc=0
check() { local name=$1; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else fail "$name"; rc=1; fi; }

info "== host"
check "nvidia-smi works"                   nvidia-smi -L
info "   driver $(nvidia-smi --query-gpu=driver_version --format=csv,noheader) | $(nvidia-smi --query-gpu=name,memory.total --format=csv,noheader)"
check "docker reachable"                    docker info
check "nvidia-container-toolkit installed"  command -v nvidia-ctk
check "CDI spec /etc/cdi/nvidia.yaml"       test -s /etc/cdi/nvidia.yaml
if [[ -s /etc/cdi/nvidia.yaml ]]; then
  drv=$(nvidia-smi --query-gpu=driver_version --format=csv,noheader | head -1)
  if grep -q "$drv" /etc/cdi/nvidia.yaml; then ok "CDI spec matches driver $drv"
  else fail "CDI spec does not mention driver $drv — regenerate: sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml"; rc=1; fi
fi

info "== containers"
if [[ -s /etc/cdi/nvidia.yaml ]]; then
  check "GPU visible in test container (CDI)" docker run --rm --device nvidia.com/gpu=all ubuntu:24.04 nvidia-smi -L
  if docker image inspect local-ai-lab/lamq:current >/dev/null 2>&1; then
    out=$(docker run --rm --device nvidia.com/gpu=all --entrypoint python local-ai-lab/lamq:current -c '
import torch
assert torch.cuda.is_available(), "no cuda"
p = torch.cuda.get_device_properties(0)
a = torch.randn(2048, 2048, device="cuda"); b = (a @ a).sum().item()
free, total = torch.cuda.mem_get_info()
print(f"{p.name} sm_{p.major}{p.minor} torch {torch.__version__} cuda {torch.version.cuda} free {free/2**20:.0f}/{total/2**20:.0f} MiB matmul ok")
' 2>&1) && ok "PyTorch CUDA: $out" || { fail "PyTorch CUDA test: $out"; rc=1; }
  else warn "lamq image not built yet (make build ENGINE=lamq)"; fi
fi

info "== project"
if [[ -f .env ]]; then
  load_env
  [[ -n "${LOCAL_API_KEY:-}" ]] && ok "LOCAL_API_KEY set" || { fail "LOCAL_API_KEY empty"; rc=1; }
  [[ "$(stat -c %a .env)" == 600 ]] && ok ".env mode 600" || warn ".env should be chmod 600"
  owner=$(ss -tlnH "sport = :${API_PORT:-18080}" 2>/dev/null | head -1)
  if [[ -z "$owner" ]]; then ok "port ${API_PORT:-18080} free"
  elif [[ -n "$(running_engine)" ]]; then ok "port ${API_PORT:-18080} used by $(running_engine)"
  else fail "port ${API_PORT:-18080} occupied by something else"; rc=1; fi
else warn ".env missing (make setup)"; fi
for v in hf-cache gguf kernel-cache; do
  docker volume inspect "${PROJECT}_$v" >/dev/null 2>&1 && ok "volume ${PROJECT}_$v" || info "${c_dim}  volume ${PROJECT}_$v not created yet${c_off}"
done
exit $rc
