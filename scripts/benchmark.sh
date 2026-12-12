#!/usr/bin/env bash
# Benchmark the running engine. Host side samples GPU/CPU/RAM/disk; the client
# runs in the tools container; generated code runs in network-less sandboxes.
#   scripts/benchmark.sh <engine> <profile-label> [perf|quality|all]
source "$(dirname "$0")/lib.sh"
load_env
ENGINE=${1:-$ENGINE}; LABEL=${2:-default}; SUITE=${3:-all}; valid_engine "$ENGINE"
[[ "$(running_engine)" == "$ENGINE" ]] || die "$ENGINE is not running (make start ENGINE=$ENGINE)"
FORCE_BUILD=${FORCE_BUILD:-0} "$LAB_ROOT/scripts/build.sh" tools >/dev/null
echo "bench_reasoning=${BENCH_REASONING:-low}" >&2

run="$(date +%Y%m%dT%H%M%S)-$ENGINE-$LABEL"; dir="benchmarks/results/$run"; mkdir -p "$dir"
cid=$(compose ps -q "$ENGINE")
# Physical disk under /var/lib/docker (through dm-crypt / partitions).
src=$(df --output=source /var/lib/docker 2>/dev/null | tail -1)
disk=$(lsblk -s -lno NAME,TYPE "${src:-/dev/nvme0n1}" 2>/dev/null | awk '$2=="disk"{print $1; exit}' || true)
disk=${disk:-nvme0n1}

# --- metadata (no secrets) ---
{
  echo "{"
  echo "  \"run\": \"$run\", \"engine\": \"$ENGINE\", \"label\": \"$LABEL\", \"suite\": \"$SUITE\","
  echo "  \"image\": \"$(docker inspect -f '{{.Image}}' "$cid")\","
  echo "  \"gpu\": \"$(nvidia-smi --query-gpu=name,driver_version --format=csv,noheader)\","
  echo "  \"context_size\": ${CONTEXT_SIZE:-4096},"
  if [[ $ENGINE == lamq ]]; then
    echo "  \"model\": \"$LAMQ_MODEL@$LAMQ_MODEL_REVISION\", \"router_mode\": \"$LAMQ_ROUTER_MODE\", \"global_kv\": \"$LAMQ_GLOBAL_KV\", \"extra_args\": \"$LAMQ_EXTRA_ARGS\","
  else
    echo "  \"model\": \"$LLAMACPP_MODEL\", \"gpu_layers\": \"$LLAMACPP_GPU_LAYERS\", \"n_cpu_moe\": \"$LLAMACPP_N_CPU_MOE\", \"threads\": \"$LLAMACPP_CPU_THREADS\", \"cache_type\": \"$LLAMACPP_CACHE_TYPE\", \"extra_args\": \"$LLAMACPP_EXTRA_ARGS\","
  fi
  echo "  \"page_cache_gib_at_start\": $(awk '/^Cached:/{printf "%.1f", $2/1048576}' /proc/meminfo),"
  echo "  \"last_start\": $(cat "benchmarks/results/.last-start-$ENGINE.json" 2>/dev/null || echo null)"
  echo "}"
} > "$dir/meta.json"

# --- host sampler (1 s) ---
sampler() {
  echo "t,gpu_util,vram_used_mib,gpu_temp_c,gpu_power_w,ctr_cpu_pct,ctr_mem_mib,host_mem_used_mib,host_cached_mib,disk_read_mb"
  local prev now
  prev=$(awk -v d="$disk" '$3==d{print $6}' /proc/diskstats)
  while :; do
    g=$(nvidia-smi --query-gpu=utilization.gpu,memory.used,temperature.gpu,power.draw --format=csv,noheader,nounits | tr -d ' ')
    s=$(docker stats --no-stream --format '{{.CPUPerc}},{{.MemUsage}}' "$cid" 2>/dev/null | sed -E 's/%//; s#,([0-9.]+)([KMG]i?B).*#,\1 \2#')
    cpu=${s%%,*}; mem=${s#*,}; val=${mem% *}; unit=${mem#* }
    case "$unit" in GiB) mem=$(awk -v v="$val" 'BEGIN{printf "%d", v*1024}');; KiB) mem=$(awk -v v="$val" 'BEGIN{printf "%d", v/1024}');; *) mem=$val;; esac
    read -r used cached < <(awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} /^Cached:/{c=$2} END{printf "%d %d\n", (t-a)/1024, c/1024}' /proc/meminfo)
    now=$(awk -v d="$disk" '$3==d{print $6}' /proc/diskstats)
    echo "$(date +%s.%N),$g,$cpu,$mem,$used,$cached,$(( (now - prev) * 512 / 1000000 ))"
    prev=$now; sleep 1
  done
}
sampler > "$dir/samples.csv" & spid=$!
trap 'kill $spid 2>/dev/null || true' EXIT

info "run: $dir"
compose --profile tools run --rm --no-deps tools python /opt/lab/bench.py \
  --base-url "http://$ENGINE:8080" --out "/work/$dir" --suite "$SUITE" \
  --context "${CONTEXT_SIZE:-4096}" --label "$LABEL" --reasoning-effort "${BENCH_REASONING:-low}" \
  --repeat "${BENCH_REPEAT:-2}" | tee "$dir/client.log"
kill $spid 2>/dev/null || true

# --- sandboxed code execution ---
if compgen -G "$dir/code/*" >/dev/null; then
  info "== executing generated code in sandboxes (no network, read-only, 512 MiB)"
  : > "$dir/code_results.jsonl"
  sandbox=(docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges
           --memory 512m --pids-limit 128 --user 65534:65534 --tmpfs /tmp:size=64m -v "$LAB_ROOT/$dir/code:/w:ro")
  for f in "$dir"/code/*; do
    b=$(basename "$f")
    case "$b" in
      *.py) out=$("${sandbox[@]}" python:3.12-slim timeout 30 python "/w/$b" 2>&1) ;;
      *.ts) out=$("${sandbox[@]}" node:24-slim timeout 30 node "/w/$b" 2>&1) ;;
    esac && st=$? || st=$?
    pass=false; [[ $st == 0 && "$out" == *PASS* ]] && pass=true
    printf '{"id":"%s","passed":%s,"exit":%d,"output":%s}\n' "${b%.*}" "$pass" "$st" \
      "$(printf "%s" "$out" | tail -c 400 | python3 -I -c 'import json,sys; print(json.dumps(sys.stdin.read()))')" >> "$dir/code_results.jsonl"
    $pass && ok "$b" || fail "$b (exit $st)"
  done
fi

compose --profile tools run --rm --no-deps tools python /opt/lab/summarize.py "/work/$dir"
ok "results: $dir/summary.md"
