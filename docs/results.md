# Results — 2026-12-12/13 (RTX 3060 Ti 8 GB, i5-14600K, 64 GB DDR4, 980 PRO)

Everything below was **measured** on this workstation with `scripts/benchmark.sh`, `scripts/eval-humaneval.sh` and the agent runs described below. Raw data is in `benchmarks/results/` (local only) and the combined table in `benchmarks/reports/2026-12-12.md`. Upstream claims are labeled as such.

## Summary of findings
1. **Engine choice:** llama.cpp beats LookAtMyQuant by an order of magnitude on this hardware. Same model (Qwen4-35B-A3B), both fitting in about 7 GB of VRAM: llama.cpp UD-IQ4_XS decodes at 44 tok/s untuned versus 4.2–4.7 tok/s for the LAMQ 5.3 split. LAMQ's CUDA split runtime is bound by one Python thread (one core at 100%, GPU about 42% busy), which matches upstream's own figures. LAMQ stays supported but is not recommended here.
2. **Tuning:** two llama.cpp settings mattered.
   - MTP speculative decoding with the head already inside the GGUF: about +45% decode on code (44.7 → 60–65 tok/s), under +10% on prose.
   - Larger physical batches (`-ub 2048`): about 2× prefill (725 → 1,310 tok/s on a 10K prompt), because CPU-resident experts are streamed to the GPU once per batch.
   - These are the default profile `llamacpp-iq4xs-32k`. Peak VRAM is 7.24 GB.
   - No gain: threads beyond 6, f16 KV cache, P-core pinning, polling, a smaller `--fit` margin.
3. **Long context works within the VRAM budget:**
   - Needle recall passed at 8K, 16K, 32K and 64K, with VRAM flat at about 6.9 GB because `--fit` moves experts to the CPU as the KV cache grows.
   - On the tuned default, a fresh 25K prompt gets its first token in 18 s.
4. **Quality:**
   - HumanEval+ pass@1 is **89.6%** (146/163, strict EvalPlus tests).
   - The in-house 16-check suite passes completely on llama.cpp; LAMQ passed 11/13 (it ignores `response_format` and broke one instruction).
   - MTP leaves quality unchanged (same 146/163) but is not bit-identical: 5 failures differ in each direction because batched verification changes rounding.
5. **Coding agents work against the local API:**
   - Claude Code (Anthropic `/v1/messages`), Codex CLI (`/v1/responses`) and OpenCode (`/v1/chat/completions`) each completed two real tasks: a bug fix plus feature with tests, and a cross-file change in this repo. Each finished in 44–155 s.
   - Only one factual slip in an explanation (OpenCode).
   - llama.cpp's prefix cache absorbs Claude Code's large system prompt.
6. **Operations:**
   - Setup, doctor, smoke tests, offline mode, update check, rollback guard and soft uninstall were all verified, without touching the 10 unrelated containers on this host.
   - Host changes are limited to the NVIDIA Container Toolkit plus a CDI spec (`docs/host-changes.md`).
7. **Biggest risk:** gaming on the same GPU while an engine holds VRAM crashed the nvidia-open driver and forced a hard reboot. `make start` now warns and requires confirmation when VRAM is short; the rule is no games while an engine is loaded.
8. **Gotchas found on the way:** see `docs/troubleshooting.md`.
   - The Spanish locale's comma decimals broke shell arithmetic.
   - The llama.cpp web UI requires gzip.
   - LAMQ `/health` needs auth.
   - Compose rejects env secrets on read-only services.
   - The Qwen4 template accepts only `reasoning_effort` low/high/xhigh.
   - Dataset test HumanEval/32 is broken upstream.

Conditions: greedy decoding (temp 0, seed 1234), `reasoning_effort=low` unless the case sets another, one request at a time, page cache warm (model files resident in RAM), desktop running (about 0.6–0.7 GB VRAM).

## Optimized default (measured 2026-12-12, evening)
After the comparison below, llama.cpp was tuned further. Two changes gave real gains; everything else stayed within run-to-run noise.

| Setting | Decode, code (400 tok) | Decode, prose | Prefill (10K prompt) | Peak VRAM |
|---|---|---|---|---|
| Baseline (`--fit`, 6 threads, q8_0 KV) | 44.7 tok/s | 44.4 | 725 tok/s | 6.96 GB |
| + MTP speculative decoding (`--spec-type draft-mtp`) | **64.9** (82% draft acceptance) | 48.1 (51%) | 599 | 7.20 GB |
| + `-b 2048 -ub 2048` (**new default**) | 60–63 | 44–46 | **1,310** | 7.24 GB |
| + `-b 4096 -ub 4096` (opt-in profile `llamacpp-iq4xs-32k-maxprefill`) | 57 | 42 | 1,614 | 7.54 GB |

- **MTP** uses the multi-token-prediction head that the unsloth GGUF already ships, so no extra download is needed. Accepted tokens are verified by the full model, so quality is preserved. Batched verification changes floating-point rounding, though, so individual greedy answers can differ from a run without MTP (see HumanEval+ below). The gain depends on content: about +40% on code, under +10% on free prose. Draft length 3 (the default) beat 2, 4 and 5.
- **Larger physical batches** roughly double prompt processing, because expert weights held in host RAM are streamed to the GPU once per batch instead of once per 512 tokens.
- **Full suite on the new default:** 16/16 checks, 0 failed requests. On the 2.7K prompt, first token in 1.6 s (was 2.8 s), cold prefill 964 tok/s (was 515), decode 48 tok/s. 32K needle: 5/5; a fresh 25.5K prompt gets its first token in 18.3 s (was 32.2 s) at 1,395 tok/s prefill, with decode 52 tok/s (was 35.5).
- **No gain (within noise):** f16 KV cache (slightly slower), pinning to P-cores (`-C 0x555 --cpu-strict 1`), `--poll 100`, `-tb 12`, `--fit-target 512` (uses 0.5 GB more VRAM, no clear gain; the 1 GB margin is kept for safety).
- **Noise:** draft acceptance varied 0.72–0.82 between identical runs, so decode differences under about 5 tok/s are not significant.

### HumanEval+ (163 problems, pass@1, greedy, `reasoning_effort=low`)
| Config | Passed | pass@1 | Total generation time | Median decode | MTP acceptance |
|---|---|---|---|---|---|
| Default (MTP + 2048 batches) | 146/163 | **89.6%** | **19.1 min** | **65.1 tok/s** | 89% |
| Same without MTP | 146/163 | 89.6% | 25.7 min | 43.5 tok/s | n/a |

- **Same quality, faster:** identical score, while MTP finishes the run 25% faster with 50% higher median decode speed.
- **Different answers:** 12 of the 17 failures are shared; 5 differ in each direction. This shows that batched verification changes some greedy answers without changing quality overall.
- **Edge cases:** each run had one truncated answer (4096 tokens) and one 30 s timeout.
- **Caveat:** HumanEval is likely in the training data. Use this as a comparison between configurations, not an absolute capability figure. The harness was validated first with the reference solutions (163/163). How to run it: `docs/benchmarking.md`.

## Coding-agent end-to-end tests (2026-12-12)
- **Method:** each CLI ran non-interactively against the default llama.cpp profile with a throwaway config directory, so the user's real configs were untouched. Tools were restricted to file edits plus the one test command.
- **Grading was done outside the agent:**
  - Task A: visible tests, a hidden test of the requested method, and a check that the test file was unchanged.
  - Task B: rendering the entrypoint with the new setting on and off, plus a syntax check.

| Task | Claude Code 2.1.345 | Codex CLI 0.177.1 | OpenCode 2.5.1 |
|---|---|---|---|
| A. Fix 2 bugs in a Python module, add `most_valuable(n)` with its own test | ✓ 74 s, 9 turns | ✓ 55 s | ✓ 44 s |
| B. Explain how the API key reaches llama.cpp, add `LLAMACPP_WEBUI` across 3 files | ✓ 155 s | ✓ 53 s | ✓ 81 s (one wrong detail in the explanation) |

- **Scope:** all agents changed only the files the task required.
- **Configs:** the working configs are in `docs/integrations.md`. They include `ANTHROPIC_DEFAULT_HAIKU_MODEL` for Claude Code and `"tool_call": true` for OpenCode.
- **Warnings:** both are harmless — `unrecognized_model` (Claude Code) and fallback model metadata (Codex).
- **Limits:** two tasks per agent is a smoke test of the tool-calling loop, not a ranking of agents. Hermes, OpenClaw and Unimatrix were not run.

## Performance (initial engine comparison)
| Engine / config | Load | Prefill (2.7K-token prompt) | Time to first token, 2.7K prompt | Decode | Peak VRAM | Host RAM used (peak) | GPU util (avg) | Engine CPU |
|---|---|---|---|---|---|---|---|---|
| LAMQ 5.3 split, stock | 10–21 s | ~53 tok/s | ~52 s | **4.2 tok/s** | 6.6 GB | 14.2 GB | 43% | 1 core (100%) |
| LAMQ 5.3 split, balanced | 16 s | ~58 tok/s | ~47 s | 4.3 tok/s | 6.75 GB | 14.7 GB | 42% | 1 core |
| LAMQ 5.3 split, fast | 11 s | ~68 tok/s | ~41 s | 4.7 tok/s | 6.5 GB | 14.4 GB | 42% | 1 core |
| llama.cpp UD-IQ4_XS, `--fit`, 6 threads | 6–11 s | **515 tok/s** | 5.3 s | **44 tok/s** | 6.8 GB | 13.5 GB | 46% | ~2.3 cores |
| … 8 / 12 / 14 threads | | 513 / 486 / 524 | | 41 / 42 / 43 | same | same | | |
| … `--load-mode none` | 11 s | ~720 tok/s | 3.8 s | 44 tok/s | 6.9 GB | **26.8 GB** | 50% | |

llama.cpp repeats an identical prompt prefix in about 0.07 s (slot prefix cache). LAMQ prompt caching is disabled in this deployment (see D5 in decisions.md).

### Context scaling (llama.cpp UD-IQ4_XS, needle recall)
| `CONTEXT_SIZE` | Needles passed | Largest prompt → first token | Decode at largest | Peak VRAM | Host RAM used (peak) |
|---|---|---|---|---|---|
| 8K | 3/3 | ~6.6K words → 7.2 s | 37 tok/s | 6.9 GB | 14.1 GB |
| 16K | 4/4 | ~14.8K → 15.6 s | 37.5 tok/s | 6.9 GB | 14.6 GB |
| 32K | 5/5 | ~31K → 32 s | 35.5 tok/s | 6.8 GB | 14.7 GB |
| 64K | 6/6 | ~64K → 71 s | 31 tok/s | 6.9 GB | 15.3 GB |

`--fit` keeps VRAM flat by moving more experts to CPU as the KV cache grows. Qwen4's hybrid linear and sparse attention keeps the KV cache small. LAMQ context scaling beyond 4K was not tested, because 4.2 tok/s already makes long contexts impractical.

## Quality (prompt suite, 13 checks at 4K context)
| Case | LAMQ 5.3 stock | llama.cpp UD-IQ4_XS |
|---|---|---|
| Instruction format, 2× reasoning | ✓ ✓ ✓ | ✓ ✓ ✓ |
| Python implement / debug / refactor (executed in sandbox) | ✓ ✓ ✓ | ✓ ✓ ✓ |
| Python unit tests (executed) | ✗ (added `unittest.main()` against the instruction) | ✓ |
| TypeScript generic (executed with Node 24) | ✓ | ✓ |
| JSON extraction | ✓ | ✓ |
| Schema-constrained output (`response_format`) | ✗ (ignored, answered in markdown) | ✓ |
| Tool call (OpenAI tools) | ✓ | ✓ |
| Multi-turn recall | ✓ | ✓ |
| 1.4K needle | ✓ | ✓ |
| **Total** | **11/13** | **13/13** |

A 13-item suite is a smoke-level comparison, not a quality ranking. Both runs are the same base model at different quantizations. Upstream reports the LAMQ 5.3 split at parity with its 14 GB build on AIME/GPQA/LiveCodeBench (claim, not verified here).

## API compatibility (verified)
| | LAMQ | llama.cpp |
|---|---|---|
| `/v1/models`, chat, streaming, system messages | ✓ | ✓ |
| `/v1/messages` (Anthropic) text | ✓ | ✓ |
| `/v1/messages` tool use | not tested | ✓ (`tool_use` block) |
| `/v1/responses` | upstream documents it; not tested | ✓ |
| OpenAI tools | ✓ (auto/none only) | ✓ |
| `response_format` json_schema | ✗ | ✓ |
| Web UI | ✓ (`/`) | ✓ (`/`, needs gzip-capable client) |
| Auth (401 without key) | ✓ (also on `/health`) | ✓ |
| Fully offline (`--network none`) | ✓ | ✓ |
| `reasoning_effort` values | none…max | Qwen4 template accepts low / high / xhigh only |

## Recommendation for this workstation
**llama.cpp + unsloth UD-IQ4_XS with `--fit` placement, 6 threads, KV q8_0, MTP speculative decoding, 2048 batches, `CONTEXT_SIZE=32768`** (`make profile P=llamacpp-iq4xs-32k`). It is 10–15× faster decode and over 20× faster prefill than LAMQ, passes every check, and stays at about 7.2 GB of VRAM.

LookAtMyQuant works on the 3060 Ti and stays a supported engine (`make start ENGINE=lamq`). Its CUDA split runtime is bound by a single Python thread (one core at 100%, GPU about 42% busy), so router modes only change speed by about 10%. This matches upstream's own CUDA split figures (H100: 3.4–3.7 tok/s). Its advantage is a lower VRAM floor, which does not matter on this GPU because llama.cpp's `--fit` fits in the same budget.

Not downloaded, because results did not justify it: LAMQ 3.5 split (same single-thread bottleneck), LAMQ legacy "sweetspot" split, UD-Q4_K_XL (IQ4_XS already passes every check; download it with `make download MODEL=gguf-q4kxl` if you want a higher-precision comparison).

## Unresolved issues and limitations
1. **Driver crash (2026-12-12):** engine plus a game on the same GPU led to a kernel NULL dereference in nvidia-open 620.85.02 and a hard reboot. Rule: no games while an engine is loaded. See troubleshooting.md.
2. **LAMQ CUDA split is CPU-bound:** a single Python thread limits it. Not fixable by configuration. Track upstream. `ninja` and nvcc are missing in the image, so the CUDA FWHT kernel falls back to Triton (impact unmeasured, probably minor next to the Python bottleneck).
3. **LAMQ prompt caching off:** upstream disables it when auth is on or the bind is not loopback, which a container requires. A host-network, loopback-only profile is possible if needed.
4. **LAMQ `response_format` unsupported;** forced `tool_choice` returns HTTP 400 (upstream docs).
5. **MTP speculative decoding** is on by default. It costs about 9% prefill and about 0.25 GB VRAM. Remove `--spec-type draft-mtp` from `LLAMACPP_EXTRA_ARGS` if VRAM is tight. The context-scaling table predates it; only the 32K point was re-measured.
6. **Cold page cache:** all numbers are warm. After a reboot the first requests read the model from NVMe. A true cold measurement needs `drop_caches` (host-wide; not run without approval).
7. Larger-GPU profiles (`gpu-24gb.env`) are untested placeholders.
8. Agent tests covered Claude Code, Codex and OpenCode with two tasks each. Hermes, OpenClaw and Unimatrix are documented only.
9. HumanEval+ is likely in the model's training data, so use it to compare configurations, not as an absolute capability figure. The quantizations UD-IQ3_XXS and UD-Q4_K_XL were not evaluated.
