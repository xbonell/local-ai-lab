# Decision record

| # | Decision | Rationale |
|---|---|---|
| D1 | Expose the GPU through CDI (`nvidia.com/gpu=all`), not the nvidia runtime | Docker 29 already has CDI enabled. Avoids editing daemon.json and restarting Docker, which would bounce 10 running containers. |
| D2 | Docker named volumes on `/` (980 PRO, PCIe 4) | Faster drive for cold expert streaming, clean uninstall, no uid issues. A bind override exists via `MODEL_STORAGE_PATH`. |
| D3 | Both engines on port 18080 with the alias `inference` | Clients stay the same when the engine changes. |
| D4 | LAMQ serves a pinned local snapshot path, not a repo id | `lamq serve` has no `--revision` flag. A local path also works offline (`HF_HUB_OFFLINE=1`). |
| D5 | LAMQ binds 0.0.0.0 inside the container, with an API key | Upstream refuses non-loopback binding without `LAMQ_API_KEY`. Side effect: upstream turns off prompt/prefix caching when auth is on or the bind is not loopback. A host-network loopback profile is possible later if caching is needed. |
| D6 | llama.cpp placement left to `--fit` by default | v1.1.1 sizes `-ngl` and MoE CPU placement automatically, leaving `--fit-target` free (1 GiB). Hand-set `N_CPU_MOE` is used for tuning. |
| D7 | Current v0.6.2-format splits, not the Dec-05 "sweetspot" splits | The current splits are what upstream documents and benchmarks. The legacy repo stays in the catalogue for an optional test. |
| D8 | No monitoring stack, gateway, Ollama or Open WebUI | `nvidia-smi`, `docker stats` and `/proc` cover the metrics. Both engines ship a web UI. |
| D9 | Images tagged `:candidate`, `:current` and `:previous` | A candidate is promoted only after smoke tests pass. Rollback is a tag swap. |
| D10 | Containers run as uid 1000 | Benchmark results written to the bind mount stay owned by the host user. |
