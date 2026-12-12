#!/usr/bin/env bash
# Stop the project's inference engines (releases the GPU). Containers are
# removed; volumes, images and configuration are kept.
source "$(dirname "$0")/lib.sh"
load_env
compose --profile lamq --profile llamacpp stop -t 30
compose --profile lamq --profile llamacpp rm -f >/dev/null
ok "engines stopped; VRAM free: $(gpu_free_mib) MiB"
