#!/usr/bin/env bash
# soft: remove project containers + network; keep models, config, caches, results.
# full: also project images, project volumes (model weights, caches) and .env.
# Scoped strictly to the local-ai-lab compose project. Never runs global prune.
source "$(dirname "$0")/lib.sh"
mode=${1:-soft}
[[ -f .env ]] && load_env || true
all_profiles=(--profile lamq --profile llamacpp --profile tools)
case "$mode" in
soft)
  compose "${all_profiles[@]}" down --remove-orphans
  ok "soft uninstall done (volumes, images, .env, results kept)" ;;
full)
  warn "This deletes: local-ai-lab containers, network, images local-ai-lab/*, volumes:"
  docker volume ls --filter label=com.docker.compose.project=$PROJECT --format '   {{.Name}}' >&2
  warn "and .env + secrets/. Benchmark results in ./benchmarks are kept. Host toolkit/CDI untouched."
  read -r -p "Type 'local-ai-lab' to confirm: " r </dev/tty
  [[ "$r" == local-ai-lab ]] || die "aborted"
  compose "${all_profiles[@]}" down --remove-orphans --volumes
  docker images --format '{{.Repository}}:{{.Tag}}' | grep '^local-ai-lab/' | xargs -r docker rmi
  rm -f .env .env.bak; rm -rf secrets
  ok "full uninstall done. Host changes (toolkit, CDI) are documented in docs/host-changes.md" ;;
*) die "usage: uninstall.sh soft|full" ;;
esac
