#!/usr/bin/env bash
# HumanEval+ pass@1 (greedy) against the running engine.
#   scripts/eval-humaneval.sh <label>              full run (164 problems)
#   LIMIT=10 scripts/eval-humaneval.sh <label>     first N problems
#   scripts/eval-humaneval.sh --canonical          grade reference solutions (harness self-check)
#   RESUME=<run dir> scripts/eval-humaneval.sh x   continue an interrupted run
source "$(dirname "$0")/lib.sh"
load_env
FORCE_BUILD=${FORCE_BUILD:-0} "$LAB_ROOT/scripts/build.sh" tools >/dev/null
docker image inspect local-ai-lab/sandbox:current >/dev/null 2>&1 && [[ "${FORCE_BUILD:-0}" != 1 ]] \
  || docker build -q -t local-ai-lab/sandbox:current benchmarks/sandbox >/dev/null
tools() { compose --profile tools run --rm --no-deps -e HF_HUB_OFFLINE="${HF_HUB_OFFLINE:-0}" tools python /opt/lab/humaneval.py "$@"; }
[[ -f benchmarks/data/humanevalplus/test.jsonl ]] || tools fetch

if [[ "${1:-}" == --canonical ]]; then
  dir="benchmarks/results/$(date +%Y%m%dT%H%M%S)-humaneval-canonical"; mkdir -p "$dir"
  tools canonical --out "/work/$dir"
else
  ENGINE=$(running_engine); [[ -n "$ENGINE" ]] || die "no engine running (make start)"
  LABEL=${1:-default}
  dir=${RESUME:-"benchmarks/results/$(date +%Y%m%dT%H%M%S)-$ENGINE-$LABEL-humaneval"}; mkdir -p "$dir"
  extra=$([[ $ENGINE == lamq ]] && echo "$LAMQ_EXTRA_ARGS" || echo "$LLAMACPP_EXTRA_ARGS")
  printf '{"engine": "%s", "label": "%s", "context_size": %s, "extra_args": "%s", "reasoning_effort": "%s", "dataset": "evalplus/humanevalplus@d32357cf"}\n' \
    "$ENGINE" "$LABEL" "${CONTEXT_SIZE:-4096}" "$extra" "${BENCH_REASONING:-low}" > "$dir/meta.json"
  info "run: $dir"
  tools gen --base-url "http://$ENGINE:8080" --out "/work/$dir" --reasoning-effort "${BENCH_REASONING:-low}" \
    --limit "${LIMIT:-0}" | tee -a "$dir/client.log"
fi

info "== grading in sandbox (no network, read-only, 1 GiB, 30 s per problem)"
docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
  --memory 1g --pids-limit 256 --tmpfs /tmp:size=256m -v "$LAB_ROOT/$dir/code:/w:ro" \
  local-ai-lab/sandbox:current python /opt/grade.py 30 > "$dir/grades.jsonl"
tools summarize --out "/work/$dir"
ok "results: $dir/summary.json"
