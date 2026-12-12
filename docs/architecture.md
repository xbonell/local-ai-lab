# Architecture

```
 clients (curl, OpenCode, Claude Code, agents)          other compose projects
        │  http://127.0.0.1:18080  (Bearer LOCAL_API_KEY)        │ http://inference:8080
        │  https://api.local-ai-lab.localhost (opt-in portless)  │ (join local-ai-lab_default)
        ▼                                                         ▼
 ┌──────────────── compose project: local-ai-lab ─────────────────────────────┐
 │  profile lamq                         profile llamacpp                      │
 │  ┌──────────────────────────┐         ┌──────────────────────────┐          │
 │  │ lamq  (lamq serve --ui)  │   XOR   │ llamacpp (llama-server)  │          │
 │  │ torch 2.14 cu130, Triton │         │ v1.1.1 CUDA13, --fit     │          │
 │  └──────┬─────────┬─────────┘         └──────┬───────────────────┘          │
 │   hf-cache   kernel-cache                   gguf (ro)                       │
 │  profile tools: downloads + benchmark client (no GPU, no docker socket)     │
 └────────────────────────────────────────────────────────────────────────────┘
        │ CDI device nvidia.com/gpu=all (/etc/cdi/nvidia.yaml)
        ▼
   RTX 3060 Ti 8 GB · 64 GB RAM (page cache) · 980 PRO NVMe (/var/lib/docker)
```

## Components
- **Engines** share host port 18080 and the network alias `inference`, so clients do not change when switching engines. Only one runs at a time; `start.sh` refuses otherwise.
- **lamq**: `lamq serve --device cuda` from LookAtMyQuant (pinned commit). Serves the pinned Hugging Face snapshot straight from the `hf-cache` volume, offline by default.
- **llamacpp**: thin non-root layer over the official image (pinned digest). GGUF shards in the `gguf` volume, mounted read-only.
- **tools**: downloads at pinned revisions and runs the benchmark client. Generated code from benchmarks runs in separate sandbox containers with no network, a read-only root, all capabilities dropped and 512 MiB of memory.

## Memory model on 8 GB VRAM
| Engine | VRAM | Host RAM / page cache | Disk |
|---|---|---|---|
| LAMQ 5.3 split | dense layers, head, 1,956 hot experts (4.59 GB) + KV + CUDA context | cold experts (9.6 GB), BF16 embedding (1.0 GB), n-gram table (6.9 GB) read with `pread` and cached by the kernel | the same files, on a cold start |
| llama.cpp hybrid | attention, shared tensors, the experts `--fit` can place | remaining experts mmapped (~20–30 GB) | the GGUF shards, on a cold start |

Page cache is charged to the container's cgroup. Do not set a container memory limit below model plus cache, or every read goes back to disk.

## Hardening
Non-root (uid 1000), `init`, `read_only` root with tmpfs `/tmp`, `cap_drop: ALL`, `no-new-privileges`, no Docker socket, no home or repository mounts, port bound to localhost, API key passed as a Compose secret (file), Hugging Face telemetry off. Docker is not a VM: a container escape or kernel/driver bug would still reach the host.
