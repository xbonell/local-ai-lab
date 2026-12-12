#!/usr/bin/env bash
# Start one inference engine. Refuses if another engine or a large foreign GPU
# workload is present. Never stops anything it did not start.
source "$(dirname "$0")/lib.sh"
load_env
ENGINE="${1:-${ENGINE:-lamq}}"; valid_engine "$ENGINE"

current=$(running_engine)
if [[ -n "$current" && "$current" != "$ENGINE" ]]; then
  die "$current is running and holds the GPU. Run: make stop"
elif [[ "$current" == "$ENGINE" ]]; then
  ok "$ENGINE already running at $(api_url)"; exit 0
fi

foreign=$(foreign_gpu_compute_mib)
if (( foreign > 1024 )); then
  warn "Other GPU compute processes hold ${foreign} MiB:"
  nvidia-smi --query-compute-apps=pid,process_name,used_memory --format=csv,noheader >&2
  confirm "Start anyway (may OOM)?" || die "aborted; free the GPU first (nothing was stopped)"
fi
# Non-desktop GPU users (games, browsers with big allocations, other ML).
others=$(nvidia-smi | awk '/Processes:/{p=1} p && $1=="|" && $2 ~ /^[0-9]+$/ {n=$(NF-2); m=$(NF-1); print n, m}' \
         | grep -vE '^(Hyprland|Xwayland|quickshell|\.\.\.)' || true)
[[ -n "$others" ]] && { warn "Other GPU processes:"; printf '   %s\n' "$others" >&2; }
warn "Do not start games or other GPU-heavy apps while an engine is loaded: on 2026-12-12 an"
warn "engine + game VRAM collision crashed nvidia-open 620.85.02 (kernel NULL deref, hard reboot)."
vram0=$(gpu_free_mib); info "VRAM free before start: ${vram0} MiB"
if (( vram0 < ${MIN_FREE_VRAM_MIB:-6500} )); then
  warn "Only ${vram0} MiB VRAM free (< ${MIN_FREE_VRAM_MIB:-6500})."
  confirm "Start anyway?" || die "aborted; close GPU apps first"
fi
t0=$(date +%s.%N)
compose --profile "$ENGINE" up -d --no-build "$ENGINE"
wait_healthy "$ENGINE" "${START_TIMEOUT:-1200}"
t1=$(date +%s.%N); vram1=$(gpu_free_mib)
info "VRAM free after load:  ${vram1} MiB (engine uses ~$((vram0 - vram1)) MiB)"
mkdir -p benchmarks/results
printf '{"engine":"%s","started":"%s","load_s":%.1f,"vram_free_before_mib":%s,"vram_free_after_mib":%s}\n' \
  "$ENGINE" "$(date -Iseconds)" "$(awk -v a="$t0" -v b="$t1" 'BEGIN{print b-a}')" "$vram0" "$vram1" > "benchmarks/results/.last-start-$ENGINE.json"
ok "API:    $(api_url)/v1  (Bearer \$LOCAL_API_KEY)"
ok "Web UI: $(api_url)/"
