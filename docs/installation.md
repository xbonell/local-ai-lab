# Installation and operation

## Prerequisites (verified on this host 2026-12-12)
- NVIDIA driver with `nvidia-smi` working (620.85.02 tested)
- Docker Engine with CDI (29.10.1) and Compose v2 (5.8.1)
- `nvidia-container-toolkit` and `/etc/cdi/nvidia.yaml` (see host-changes.md)

## First run
```bash
make preflight            # read-only audit
make setup ENGINE=lamq    # asks before host changes and downloads; idempotent
```
`setup` does the following: checks prerequisites, offers the toolkit/CDI install, tests GPU visibility in a container, creates `.env` (never overwrites one) with a random `LOCAL_API_KEY`, builds images, downloads the configured model, starts the engine, runs the smoke tests and prints the URLs.

## Daily use
```bash
make start ENGINE=lamq        # or llamacpp
make status | make logs | make gpu
make smoke
make stop                     # releases the GPU
make download MODEL=gguf-iq4xs
make benchmark ENGINE=lamq PROFILE=5.3-stock
make report
```
Switch engines with `make stop`, then `make start ENGINE=…`. Starting while the other engine runs is refused, and nothing is killed automatically.

## Update and rollback
```bash
make update                                   # show pinned vs upstream versions
make update ENGINE=lamq REF=<commit-sha>      # build candidate, smoke-test, promote
make update ENGINE=llamacpp REF=server-cuda13-v1.1.2
make rollback ENGINE=lamq                     # swap :current and :previous
```
After a promotion, update the pin in `compose.yaml` (`LAMQ_REF`) or `engines/llamacpp/Dockerfile` (`BASE`) and commit. Model volumes are never touched. History goes to `config/versions.log`.

## Uninstall
- `make uninstall` (soft): removes containers and the network. Models, caches, `.env` and results stay.
- `make uninstall-full`: asks you to type the project name, then removes project containers, the network, `local-ai-lab/*` images, project volumes (model weights, kernel caches) and `.env`. Benchmark results in the repo stay. It never runs `docker system prune` and never touches other projects or the host toolkit. Reverse the host changes by hand using docs/host-changes.md.

## Offline operation
`HF_OFFLINE=1` (the default) sets `HF_HUB_OFFLINE=1` in the lamq container, and llama.cpp reads local files only. Once models are downloaded, inference needs no network. Downloads and image builds still need internet.
