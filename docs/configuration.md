# Configuration

All settings live in `.env` (template: `.env.example`). Entrypoints translate them into each engine's real flags:

| Project variable | LookAtMyQuant (`lamq serve`) | llama.cpp (`llama-server`) |
|---|---|---|
| `LAMQ_MODEL` + `LAMQ_MODEL_REVISION` | local snapshot path `hf-cache/hub/models--…/snapshots/<rev>` | — |
| `LAMQ_ROUTER_MODE` | `--router-mode stock\|balanced\|fast` | — |
| `LAMQ_GLOBAL_KV` | `--global-kv auto\|bf16\|q8_0\|q4_0\|host_q8` | — |
| `LAMQ_REASONING_EFFORT` | `--reasoning-effort` | — (per request) |
| `LLAMACPP_MODEL` | — | `--model /models/<path to shard 1>` |
| `LLAMACPP_GPU_LAYERS` | — | `--n-gpu-layers` (empty = `--fit` auto) |
| `LLAMACPP_N_CPU_MOE` | — | `--n-cpu-moe` (empty = `--fit` auto) |
| `LLAMACPP_CPU_THREADS` | — | `--threads` |
| `LLAMACPP_CACHE_TYPE` | — | `--cache-type-k/-v` |
| `CONTEXT_SIZE` | `--context` | `--ctx-size` |
| `MAX_CONCURRENT_REQUESTS` | single stream on CUDA (fixed upstream) | `--parallel` |
| `LOCAL_API_KEY` | `LAMQ_API_KEY` (read from `/run/secrets/api_key`) | `--api-key-file /run/secrets/api_key` |
| `API_HOST` / `API_PORT` | host side of the port mapping | same |
| `*_EXTRA_ARGS` | appended verbatim | appended verbatim |

Ready-made overrides are in `config/profiles/*.env`. Apply one by copying its lines into `.env` (it is not sourced automatically).

## LAN access (opt-in)
Set `API_HOST=0.0.0.0` and restart. The API key is already required. Traffic is plain HTTP, so use it only on trusted networks or behind TLS. `ufw-docker` is installed on this host: published Docker ports can bypass ufw unless ufw-docker rules are applied. Check this before exposing anything.

## Hostname via portless (opt-in)
`make portless` creates `https://api.local-ai-lab.localhost` → 18080 on your existing portless proxy. `make portless-remove` undoes it.

## Out-of-memory fallbacks
LAMQ, in order: `LAMQ_GLOBAL_KV=q8_0` → `host_q8` → `CONTEXT_SIZE=2048` → switch to the 3.5 split (`config/profiles/lamq-3.5-stock.env`) → close GPU-heavy desktop apps (browsers with hardware acceleration).
llama.cpp: drop to `-ub 512` (remove `-b 2048 -ub 2048`), drop `--spec-type draft-mtp`, let `--fit` decide (leave GPU_LAYERS/N_CPU_MOE empty), raise the margin with `LLAMACPP_EXTRA_ARGS="--fit-target 1536"`, or raise `LLAMACPP_N_CPU_MOE`.

## Larger GPUs
Nothing assumes 8 GB. With 24 GB or more, use the whole LAMQ packs (`…-11.8GB`, `…-14.0GB`, `…-18.6GB`; add them to models.yaml with a verified revision) or let llama.cpp `--fit` keep more experts on the GPU. See `config/profiles/gpu-24gb.env`. Multi-GPU: CDI exposes `nvidia.com/gpu=all`, and llama.cpp splits automatically (`--split-mode`). LAMQ CUDA uses one device (`--device cuda:N`).
