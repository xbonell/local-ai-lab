#!/usr/bin/env bash
# Download one catalogued model (config/models.yaml) at its pinned revision.
# Shows repo/revision/size/free space and asks before downloading.
source "$(dirname "$0")/lib.sh"
load_env
id=${1:?usage: download-model.sh <model-id from config/models.yaml>}
"$LAB_ROOT/scripts/build.sh" tools >/dev/null
run() { compose --profile tools run --rm --no-deps tools python /opt/lab/download.py "$@"; }
run "$id" --plan || die "plan failed"
confirm "Download now? (complete files are skipped)" || die "aborted"
run "$id"
