# Troubleshooting

| Symptom | Check / fix |
|---|---|
| `could not select device driver` / `unresolvable CDI devices nvidia.com/gpu=all` | `make doctor`. Regenerate the spec: `sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml` (needed after driver upgrades). |
| `FATAL: pinned snapshot not found` | `make download MODEL=lamq-5.3-split`. The revision in `.env` must match `config/models.yaml`. |
| `network listening requires LAMQ_API_KEY` | `LOCAL_API_KEY` is empty. Run `make setup` (generates one). |
| `CUDA out of memory` (LAMQ) | See the fallbacks in configuration.md: `LAMQ_GLOBAL_KV=q8_0`/`host_q8`, smaller context, 3.5 split, close GPU-accelerated apps (`nvidia-smi` lists them). |
| llama.cpp OOM or very slow | Leave `LLAMACPP_GPU_LAYERS`/`N_CPU_MOE` empty for `--fit`. Add `--fit-target 1536`. Check `docker stats` for swap use. |
| Health check never passes on the first LAMQ start | The first start compiles Triton kernels (cached in `kernel-cache`). `make logs`. The start timeout is 20 min (`START_TIMEOUT`). |
| Slow first tokens after a reboot | Cold page cache: cold experts and n-gram tables are read from the NVMe. Warm runs read from RAM. |
| `start.sh` refuses: other engine running | `make stop`. The scripts never kill other GPU processes. |
| Port 18080 busy | Set `API_PORT` in `.env`. |
| Browser UI cannot call the API | LAMQ UI prompts for the key. Behind portless, the Host header must be preserved (upstream note). Use `http://127.0.0.1:18080/` if it misbehaves. |
| Desktop stutters during inference | GPU shared with Hyprland. Expected under full load. Lower `CONTEXT_SIZE` or stop the engine when not in use. |

## Incident 2026-12-12: hard freeze (engine + game on the same GPU)
- 10:35 LAMQ 5.3 split loaded (37 s) and idle. 10:38:53 a game started through Lutris/GameMode on another workspace.
- 10:39:59 onward: `NVRM: dmaAllocMapping_GM107: can't update VA space for mapping`, `intermapRegisterDmaMapping: Failed to insert new mapping node` (14×).
- 10:42:30 `BUG: kernel NULL pointer dereference` in kernel mode → system froze, hard reboot.
- Cause (strong correlation, full trace lost): VRAM/VA contention between the inference engine and the game exposed an error-path bug in nvidia-open 620.85.02. Running out of VRAM should only fail an allocation, never crash the kernel.
- After reboot: model files verified by SHA-256 (all OK), other containers back up, the lab engine stayed stopped (`restart: "no"`).
- Mitigation: do not run games or other GPU-heavy apps while an engine is loaded (`make stop` first). `start.sh` lists other GPU processes and refuses if less than 6.5 GiB VRAM is free unless confirmed. If it recurs with no game running, report it upstream to NVIDIA open-gpu-kernel-modules with `journalctl -b -1 -k`.
