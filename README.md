# local-ai-lab

Containerized, local-first LLM inference lab. The primary target is **Qwen4-35B-A3B** on an RTX 3060 Ti (8 GB) with 64 GB RAM, through two interchangeable engines:

- **LookAtMyQuant** (`lamq serve`): low-VRAM split checkpoints that stream cold experts from NVMe and page cache.
- **llama.cpp** (`llama-server` v1.1.1): unsloth GGUF with hybrid CPU/GPU MoE placement.

Both serve OpenAI-compatible (`/v1/chat/completions`, `/v1/models`) and Anthropic-compatible (`/v1/messages`) APIs plus a built-in web UI on `http://127.0.0.1:18080`. No cloud account and no paid API; the key only protects the local server.

## Quick start
```bash
make preflight                 # read-only host audit
make setup ENGINE=lamq         # prerequisites, .env + key, image, model, start, smoke test
make status
make stop                      # release the GPU
make start ENGINE=llamacpp     # switch engine (one at a time)
make help                      # all commands
```
API key: `grep LOCAL_API_KEY .env`.

```bash
curl http://127.0.0.1:18080/v1/chat/completions \
  -H "Authorization: Bearer $LOCAL_API_KEY" -H 'Content-Type: application/json' \
  -d '{"model":"<id from /v1/models>","messages":[{"role":"user","content":"Hello"}]}'
```

## Layout
| Path | Purpose |
|---|---|
| `compose.yaml` | services `lamq`, `llamacpp` (profiles), `tools` (downloads/benchmarks) |
| `engines/*/` | Dockerfiles + entrypoints that map `.env` to engine flags |
| `config/models.yaml` | verified repos, pinned revisions, sizes |
| `config/profiles/` | ready-made engine/model/router combinations (`make profile P=…`) |
| `scripts/` | preflight, setup, doctor, start/stop/status, download, benchmark, update/rollback, uninstall |
| `benchmarks/` | prompt suites, runner, raw results (gitignored), reports |
| `tests/smoke/` | API smoke tests |
| `docs/` | architecture, installation, configuration, benchmarking, integrations, troubleshooting, host changes, decisions, results |

## Status and results
See `docs/results.md` for measured performance, the recommended configuration and open issues. Host modifications: `docs/host-changes.md`.
