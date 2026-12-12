#!/usr/bin/env bash
# Combine every run summary into benchmarks/reports/<date>.md
source "$(dirname "$0")/lib.sh"
load_env
"$LAB_ROOT/scripts/build.sh" tools >/dev/null
compose --profile tools run --rm --no-deps tools python /opt/lab/summarize.py --report /work/benchmarks/results /work/benchmarks/reports
