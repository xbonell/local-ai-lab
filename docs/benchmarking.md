# Benchmarking

```bash
make profile P=lamq-5.3-stock && make restart ENGINE=lamq
make benchmark ENGINE=lamq PROFILE=5.3-stock          # SUITE=perf|quality|all
make report                                           # benchmarks/reports/<date>.md
```

## What is measured
| Source | Metrics |
|---|---|
| `start.sh` → `.last-start-<engine>.json` | model load time (container up → healthy), VRAM before/after load |
| Client (`benchmarks/runner/bench.py`, tools container) | TTFT, prompt tokens/s (TTFT-based, prompts >500 tokens), decode tokens/s, completion tokens, finish reason, errors |
| Host sampler (1 s, `benchmark.sh`) | GPU utilization, VRAM, temperature, power; container CPU % and memory; host RAM used and page cache; disk read MB/s on the Docker NVMe |
| Sandboxes | pass/fail of generated Python (`python:3.12-slim`) and TypeScript (`node:24-slim`, type stripping) code, run with no network, a read-only root, all capabilities dropped, 512 MiB, 30 s |

Perf cases repeat twice: `rep0` is the first request after start (closer to cold), and later reps are warm. A true cold page-cache run needs `echo 3 | sudo tee /proc/sys/vm/drop_caches` first. That touches the whole host, so it is only done with explicit approval.

Sampling is greedy (`temperature 0`, `seed 1234`) for reproducibility. The model card's thinking-mode defaults (`temperature 1.0, top_p 0.95, top_k 20`) give different quality numbers.

## Prompt suite (`benchmarks/prompts/`)
`perf.jsonl` covers short-prompt/256-token generation and a ~1.5K-token prompt with a short answer. `quality.jsonl` covers instruction following, two reasoning items, Python (implement, debug, refactor, write unit tests), TypeScript, JSON extraction, schema-constrained output, tool calling and multi-turn recall. Long-context needle tests are generated at 2K/4K/8K/16K/32K, capped by `CONTEXT_SIZE`.

About 15 items cannot establish overall model quality. The suite is a smoke-level comparison between engines and quantizations of the same model.

## Output
`benchmarks/results/<ts>-<engine>-<label>/`: `meta.json`, `requests.jsonl`, `samples.csv`, `code/`, `code_results.jsonl`, `client.log`, `summary.json|md`. Raw results are gitignored. Reports in `benchmarks/reports/` are committed.

## HumanEval+ (`make eval`)
164 Python problems from [`evalplus/humanevalplus`](https://huggingface.co/datasets/evalplus/humanevalplus) (Apache-2.0), pinned to revision `d32357cf`. They are graded with EvalPlus's extended tests, which are much stricter than the original HumanEval.

```bash
make eval CANONICAL=1                # harness self-check: reference solutions must pass (163/163)
make eval PROFILE=<label> LIMIT=5    # quick trial
make eval PROFILE=<label>            # full run, about 11 min on the default llama.cpp profile
```
- Greedy decoding (temp 0, seed 1234), `reasoning_effort=low` (`BENCH_REASONING` overrides), 4096 max tokens. One attempt per problem, so the score is pass@1.
- **Generation:** `benchmarks/runner/humaneval.py` runs in the tools container and writes one program per problem: the solution plus the dataset's `check()`.
- **Grading:** `benchmarks/sandbox/grade.py` runs all programs in `local-ai-lab/sandbox` (python + numpy). The container has no network, a read-only root, no capabilities, runs as uid 65534 with 1 GiB of memory, and allows 30 s per problem.
- **Excluded:** `HumanEval/32`, because its dataset test crashes even on the reference solution.
- **Contamination:** HumanEval is old and very likely in the model's training data. Use the score to compare configurations and quantizations of the same model, not as an absolute capability claim.
- **Output:** `benchmarks/results/<run>-humaneval/` with `generations.jsonl`, `grades.jsonl` and `summary.json` (pass@1, truncations, timeouts, median decode speed and MTP acceptance). The dataset is cached in `benchmarks/data/` (gitignored).
