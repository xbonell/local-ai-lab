# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is
Containerized local LLM inference lab: Qwen4-35B-A3B on an 8 GB RTX 3060 Ti (64 GB RAM). There are two interchangeable engines behind one OpenAI/Anthropic-compatible API on `127.0.0.1:${API_PORT:-18080}`:
- `lamq`: LookAtMyQuant, built from a pinned git commit.
- `llamacpp`: the official llama.cpp server image, pinned by digest. This is the default and the recommended engine; see `docs/results.md`. The default profile `llamacpp-iq4xs-32k` enables MTP speculative decoding and 2048 batches. Check any new tuning against those measured numbers.

Everything runs in Docker. Python, torch and the inference engines live only inside images and never on the host.

## Commands
All operations go through `make` (`make help` lists targets). Make wraps `scripts/*.sh`, which source `scripts/lib.sh`.

```bash
make doctor                         # GPU/CDI/driver/PyTorch plumbing check
make profile P=llamacpp-iq4xs-32k   # copy config/profiles/<P>.env keys into .env (backup .env.bak)
make build ENGINE=llamacpp          # builds :candidate → promotes to :current (old → :previous); FORCE_BUILD=1 to rebuild
make start ENGINE=llamacpp          # ENGINE defaults to .env value
make smoke                          # tests/smoke/smoke.sh against the running engine
make benchmark PROFILE=<label> SUITE=perf|quality|all|needle
make eval PROFILE=<label>           # HumanEval+ pass@1 (graded in network-less sandbox); CANONICAL=1 = harness self-check
make report                         # benchmarks/reports/<date>.md from all results
make stop
bin/claude-local -p "…"              # agent wrappers (claude/codex/opencode) → scripts/local-agent.sh; auto-start engine, isolated agent config dirs
```
- No unit test suite or linter exists. Verify a change with `make smoke` against a running engine, plus `bash -n scripts/*.sh`.
- To run a single benchmark case or a custom bench, call the tools container directly: `docker compose --profile tools run --rm --no-deps tools python /opt/lab/bench.py --help`. Check `scripts/benchmark.sh` for the exact invocation and env.
- Runner scripts are baked into the image at `/opt/lab`, so edits in `benchmarks/runner/` need a rebuild before they take effect: `FORCE_BUILD=1 scripts/build.sh tools`.

## Architecture (cross-file)
- **`compose.yaml`**:
  - Profiles: `lamq`, `llamacpp`, `tools`.
  - YAML anchors:
    - `x-hardening`: read_only, cap_drop ALL, non-root uid 1000, `restart: "no"`.
    - `x-gpu`: CDI `nvidia.com/gpu=all`. There is no nvidia runtime and no daemon.json change.
    - `x-api-port`: both engines publish the same host port and share the network alias `inference`, so clients never change.
  - Only one engine can run at a time; `scripts/start.sh` enforces this.
  - `compose.storage.yaml` is added by `lib.sh`'s `compose()` wrapper when `MODEL_STORAGE_PATH` is set.
- **Config flow**:
  - `.env` (from `.env.example`) holds every knob; profiles are `.env` fragments.
  - Each `engines/<engine>/entrypoint.sh` maps those env vars to engine CLI flags. To add a knob, edit `.env.example`, `compose.yaml` (environment) and the entrypoint.
  - Quote multi-word `*_EXTRA_ARGS` values in `.env`, because the file is shell-sourced.
- **API key**:
  - `LOCAL_API_KEY` lives in `.env`. `lib.sh` `sync_secret` copies it to `secrets/api_key`, mounted as a compose file secret (`/run/secrets/api_key`).
  - Env secrets are rejected on read-only services.
  - LAMQ requires the key, because it binds a non-loopback address. Its `/health` also needs auth, so healthchecks send a Bearer header.
- **Models**:
  - `config/models.yaml` is the source of truth: repo, pinned revision and sizes.
  - `benchmarks/runner/download.py`, run in the `tools` container, verifies the Hub sha equals the pin and checks free space.
  - LAMQ splits go to the `hf-cache` volume; the LAMQ entrypoint serves the snapshot path, since `lamq serve` has no `--revision`.
  - GGUF files go to the `gguf` volume under `/models/<repo>/`.
- **Image lifecycle**:
  - `local-ai-lab/<engine>:{candidate,current,previous}`.
  - `scripts/update.sh` builds the candidate, smoke-tests it, then promotes or restores. `rollback.sh` retags `:previous`.
  - Pins are recorded in `config/versions.log`.
- **Benchmarks**:
  - `scripts/benchmark.sh` writes `benchmarks/results/<ts>-<engine>-<label>/` containing meta.json, a 1 s host sampler `samples.csv`, and bench output. Results are gitignored.
  - Generated code is executed in throwaway `--network none` read-only containers.
  - `summarize.py` produces per-run summaries and the combined report.
  - Prompts live in `benchmarks/prompts/*.jsonl`. Check types: contains, regex, json, tool_call, python_tests, ts_tests.

## Rules for this repo
- **GPU safety:**
  - Never run an engine while a game or other heavy GPU app is open. That combination crashed the nvidia-open driver and forced a hard reboot (see `docs/troubleshooting.md`).
  - Check `nvidia-smi` before starting anything.
  - Never kill other GPU processes.
- **Host and Docker:**
  - Don't change host packages, daemon.json or system services, and don't restart Docker, without explaining the impact and getting approval. Record any approved host change in `docs/host-changes.md`.
  - Never run global Docker cleanup (`docker system prune`, etc.). Never touch containers, volumes or networks outside the `local-ai-lab` project.
- **Data and docs:**
  - Don't download models without first reporting repo, revision, size and free space.
  - Don't invent performance numbers. Label every figure as measured or as an upstream claim; measured data belongs in `docs/results.md` and the reports.
- **Shell:** scripts set `LC_NUMERIC=C` because the host locale uses comma decimals. Keep numeric printf and awk under that setting. `bc` is not installed.
- **Engine quirks:**
  - llama.cpp's web UI needs a gzip-capable client (`curl --compressed`).
  - The Qwen4 template only accepts `reasoning_effort` low, high or xhigh.
  - LAMQ ignores `response_format` and is CPU-bound at about 4–5 tok/s.
- **Gitignored local-only files:** `.env`, `secrets/` and `docs/preflight-report.md` (a machine inventory). The repo is public, so keep host-specific details and other projects' names out of committed files.
