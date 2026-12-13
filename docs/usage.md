# When to use the local model

Based on the measurements in `results.md` on this workstation:
- **Speed:** about 60–65 tok/s generating code; prompts read at about 1,300 tok/s.
- **Context:** 32K tokens in practice.
- **Throughput:** one request at a time.
- **Quality:** HumanEval+ 89.6%; small agent tasks pass. Hard, multi-step work is clearly behind frontier hosted models.

**Rule of thumb:** use local for a task you could hand to a junior developer with a 10-minute explanation, where the relevant code fits in a few files. Use a frontier model when the task needs deep understanding of a large codebase.

## Good fits
| Use | Why |
|---|---|
| Private code: client code under NDA, internal repos, logs with customer data | Nothing leaves the machine; works fully offline |
| Small agent jobs: fix one failing test, add a flag across 2–3 files, mechanical renames, unit tests for one module | Matches the agent tasks that passed (44–155 s each) |
| Quick questions: explain a function, regex, SQL, shell one-liners, types and docstrings, commit messages or PR descriptions from a diff | Answers in seconds; a 10K-token diff is read in about 8 s |
| Bulk and background jobs: docstrings across a package, log or issue triage, summaries, JSON extraction | No per-token cost; HumanEval+ (164 problems) took 19 min |
| Backend for your own tools and agents; prototyping tool calling, retrieval and evals | OpenAI- and Anthropic-compatible API, working tool calls and structured output |

## Poor fits
- Large refactors, architecture decisions, subtle bugs spanning many files: reasoning depth is behind frontier models.
- Long agent sessions on big repos: Claude Code's system prompt and tools take about 15K of the 32K context, so a few file reads fill it.
- Several people or parallel sessions: the engine serves one request at a time.
- Gaming: the engine and a game must not share the GPU (see `troubleshooting.md`).

## Suggested daily setup
1. Keep your normal agent on a hosted frontier model for feature work.
2. Use `claude-local`, `codex-local` or `opencode-local` (`integrations.md`) for private repos and routine tasks.
3. Script bulk jobs against `http://127.0.0.1:18080/v1`.
4. Run `make start` when you sit down and `make stop` before gaming. Loading takes about 6 s.
