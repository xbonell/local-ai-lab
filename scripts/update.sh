#!/usr/bin/env bash
# Controlled update: show upstream state, build :candidate with the new pin,
# test it, promote only on success. Old :current is kept as :previous.
#   scripts/update.sh check
#   scripts/update.sh lamq <commit-sha>
#   scripts/update.sh llamacpp <image-tag>        (e.g. server-cuda13-v1.1.2)
source "$(dirname "$0")/lib.sh"
load_env
cmd=${1:-check}
record() { mkdir -p config; echo "$(date -Iseconds) $*" >> config/versions.log; }

case "$cmd" in
check)
  info "lamq pinned:     $(grep -oE 'LAMQ_REF: [0-9a-f]+' compose.yaml | cut -d' ' -f2)"
  info "lamq upstream:   $(curl -fsS -m 15 https://api.github.com/repos/ShinMegamiBoson/lookatmyquant/commits/main | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(d["sha"], d["commit"]["committer"]["date"], d["commit"]["message"].splitlines()[0][:70])')"
  info "llama.cpp pinned: $(grep -oE 'server-cuda13-v[0-9.]+' engines/llamacpp/Dockerfile)"
  info "llama.cpp latest: $(curl -fsS -m 15 https://api.github.com/repos/ggml-org/llama.cpp/releases/latest | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(d["tag_name"], d["published_at"])')"
  ;;
lamq|llamacpp)
  ref=${2:?new ref required}
  [[ -z "$(running_engine)" ]] || die "stop the running engine first (make stop)"
  if [[ "$cmd" == lamq ]]; then
    docker build -t local-ai-lab/lamq:candidate --build-arg LAMQ_REF="$ref" engines/lookatmyquant
  else
    digest=$(docker buildx imagetools inspect "ghcr.io/ggml-org/llama.cpp:$ref" --format '{{json .Manifest.Digest}}' | tr -d '"')
    docker build -t local-ai-lab/llamacpp:candidate --build-arg BASE="ghcr.io/ggml-org/llama.cpp:$ref@$digest" engines/llamacpp
  fi
  # Test the candidate by temporarily pointing :current at it.
  had_current=0; docker image inspect "local-ai-lab/$cmd:current" >/dev/null 2>&1 && had_current=1
  (( had_current )) && docker tag "local-ai-lab/$cmd:current" "local-ai-lab/$cmd:previous"
  docker tag "local-ai-lab/$cmd:candidate" "local-ai-lab/$cmd:current"
  if "$LAB_ROOT/scripts/start.sh" "$cmd" && "$LAB_ROOT/tests/smoke/smoke.sh"; then
    "$LAB_ROOT/scripts/stop.sh"
    record "$cmd promoted ref=$ref"
    ok "promoted. Update the pin in $( [[ $cmd == lamq ]] && echo compose.yaml LAMQ_REF || echo engines/llamacpp/Dockerfile BASE ) to $ref and commit."
  else
    "$LAB_ROOT/scripts/stop.sh" || true
    (( had_current )) && docker tag "local-ai-lab/$cmd:previous" "local-ai-lab/$cmd:current"
    record "$cmd REJECTED ref=$ref"
    die "candidate failed; :current restored"
  fi
  ;;
*) die "usage: update.sh check | lamq <sha> | llamacpp <tag>" ;;
esac
