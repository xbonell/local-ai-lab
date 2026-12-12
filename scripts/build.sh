#!/usr/bin/env bash
# Build an image as :candidate, then promote it to :current (keeping the old
# :current as :previous) unless --no-promote. update.sh relies on this.
source "$(dirname "$0")/lib.sh"
svc=${1:?usage: build.sh lamq|llamacpp|tools [--no-promote]}; promote=1
[[ "${2:-}" == --no-promote ]] && promote=0
img="local-ai-lab/$svc"
case "$svc" in
  lamq)     ctx=engines/lookatmyquant ;;
  llamacpp) ctx=engines/llamacpp ;;
  tools)    ctx=benchmarks/runner ;;
  *) die "unknown image $svc" ;;
esac
if [[ "$promote" == 1 && "${FORCE_BUILD:-0}" != 1 ]] && docker image inspect "$img:current" >/dev/null 2>&1; then
  ok "$img:current exists (FORCE_BUILD=1 to rebuild)"; exit 0
fi
info "building $img:candidate from $ctx"
docker build --pull=false -t "$img:candidate" \
  --label "org.opencontainers.image.source=local-ai-lab" \
  --label "com.docker.compose.project=$PROJECT" "$ctx"
if [[ "$promote" == 1 ]]; then
  docker image inspect "$img:current" >/dev/null 2>&1 && docker tag "$img:current" "$img:previous"
  docker tag "$img:candidate" "$img:current"
  ok "$img:current updated"
fi
