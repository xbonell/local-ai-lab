#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"
load_env
info "== containers"
compose --profile lamq --profile llamacpp ps --format 'table {{.Service}}\t{{.Status}}\t{{.Ports}}'
eng=$(running_engine)
info "== active engine: ${eng:-none}"
if [[ -n "$eng" ]]; then
  code=$(curl -s -o /dev/null -w "%{http_code}" -m 5 -H "Authorization: Bearer $LOCAL_API_KEY" "$(api_url)/health" || true)
  info "   /health -> HTTP $code   API $(api_url)/v1"
  curl -s -m 5 -H "Authorization: Bearer $LOCAL_API_KEY" "$(api_url)/v1/models" | head -c 400; echo
fi
info "== GPU"
nvidia-smi --query-gpu=name,memory.used,memory.total,utilization.gpu,temperature.gpu,power.draw --format=csv,noheader
info "== volumes"
docker volume ls --filter label=com.docker.compose.project=$PROJECT --format '{{.Name}}' | while read -r v; do
  printf '   %-28s %s\n' "$v" "$(docker system df -v --format '{{range .Volumes}}{{if eq .Name "'"$v"'"}}{{.Size}}{{end}}{{end}}' 2>/dev/null)"
done
