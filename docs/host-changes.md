# Host-level modifications

Every change local-ai-lab makes outside Docker, with how to undo it. Nothing
else on the host is modified: no Docker daemon config, no Docker restart, no
firewall rule, no driver change, no host Python/CUDA packages.

| # | Date | Change | Why | Reverse |
|---|---|---|---|---|
| 1 | 2026-12-12 | `sudo pacman -S --needed nvidia-container-toolkit` (+ `libnvidia-container`), extra repo 1.20.2 | Provides `nvidia-ctk` to describe the GPU to containers | `sudo pacman -Rns nvidia-container-toolkit libnvidia-container` (only if nothing else uses GPU containers) |
| 2 | 2026-12-12 | `sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml` | Docker 29 has CDI enabled; compose requests `nvidia.com/gpu=all` from this spec. Avoids editing `/etc/docker/daemon.json` and restarting Docker (10 running containers) | `sudo rm /etc/cdi/nvidia.yaml` |
| 3 | optional (not enabled) | `sudo systemctl enable --now nvidia-cdi-refresh.path` (shipped, disabled by default) | Regenerates the CDI spec after driver upgrades | `sudo systemctl disable --now nvidia-cdi-refresh.path` |
| 4 | optional | `make portless` → `portless alias api.local-ai-lab 18080` (user-level, no sudo) | `https://api.local-ai-lab.localhost` via your existing portless proxy | `make portless-remove` |

After a driver upgrade, if containers lose the GPU: `sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml` (`make doctor` detects a stale spec).

## Docker objects created (removed by `make uninstall-full`)
- Containers / network: compose project `local-ai-lab` (`local-ai-lab_default`).
- Volumes: `local-ai-lab_hf-cache`, `local-ai-lab_gguf`, `local-ai-lab_kernel-cache`.
- Images: `local-ai-lab/{lamq,llamacpp,tools}:{current,previous,candidate}`.
- Pulled base images (shared, not auto-removed): `python:3.12-slim-bookworm`, `ubuntu:24.04`, `node:24-slim`,
  `ghcr.io/ggml-org/llama.cpp:server-cuda13-v1.1.1`. Remove manually with `docker rmi` if unused elsewhere.
