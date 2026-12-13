# Client integrations (examples only — nothing here is installed or modified)

## Verified end-to-end (2026-12-12, llama.cpp default profile, MTP on)
Each agent ran non-interactively with an isolated config directory (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`, XDG dirs for OpenCode), using the configs below.

| Task | Claude Code 2.1.345 | Codex CLI 0.177.1 | OpenCode 2.5.1 |
|---|---|---|---|
| A. Fix 2 bugs in a small Python module, add a method + its unit test, run tests (graded by visible tests, a hidden test, and test-file tamper check) | ✓ 74 s, 9 turns | ✓ 55 s | ✓ 44 s |
| B. Explain the API-key path through this repo + add `LLAMACPP_WEBUI` across 3 files (graded by rendering the entrypoint with the setting on and off) | ✓ 155 s, explanation correct | ✓ 53 s, explanation correct | ✓ 81 s, explanation had one wrong detail (named `compose()` instead of `load_env` as the caller of `sync_secret`) |

All three agents used only the files they needed. Claude Code's long system prompt was served mostly from llama.cpp's prefix cache (91K of 106K input tokens cached in task A). Harmless warnings: Claude Code logs `unrecognized_model`, and Codex logs `Model metadata … not found. Defaulting to fallback metadata`. Two tasks are a smoke test of the tool-calling loop, not a capability ranking.

All inference is local. The API key authenticates **your local server** only. No OpenAI or Anthropic account is involved.

| Setting | Value |
|---|---|
| OpenAI base URL | `http://127.0.0.1:18080/v1` |
| Anthropic base URL | `http://127.0.0.1:18080` (client appends `/v1/messages`) |
| Key | `LOCAL_API_KEY` from `.env` (`Authorization: Bearer …` or `x-api-key: …`) |
| Model id | `GET /v1/models` (LAMQ: repo basename; llama.cpp: alias, e.g. `Qwen4-35B-A3B-UD-IQ4_XS`) |
| From other containers | join the external network `local-ai-lab_default`, use `http://inference:8080/v1` |
| Hostname (opt-in) | `https://api.local-ai-lab.localhost/v1` after `make portless` |

## Endpoint support (from upstream docs and source; verified by tests/smoke and benchmarks where marked ✓)
| Feature | LookAtMyQuant | llama.cpp v1.1.1 |
|---|---|---|
| `/v1/models`, `/v1/chat/completions` | yes | yes |
| `/v1/messages` (Anthropic) | yes | yes |
| `/v1/responses` (Codex CLI) | yes (upstream docs) | yes (verified) |
| Streaming | yes | yes |
| Tools | `auto`/`none` only (a forced `tool_choice` returns HTTP 400) | yes (`--jinja`) |
| Structured output (`response_format` json_schema) | not documented | grammar-based, yes |
| Reasoning output | `reasoning_content`, `reasoning_effort` none…max | `reasoning_content`; Qwen4 template accepts `reasoning_effort` low/high/xhigh only |
| Prompt caching | **off** in this deployment (auth or non-loopback disables it upstream) | slot KV reuse |
| Concurrency | 1 stream on CUDA | `--parallel` |
| Context | `--context` (Qwen4 native 1M; limited by VRAM/KV mode) | `--ctx-size` |

The benchmark report records the measured results per feature. Protocol compatibility does not guarantee that every client works: clients rely on tool-call formats, token counting and headers in different ways.

## Wrapper scripts (easiest)
`bin/claude-local`, `bin/codex-local` and `bin/opencode-local` launch the agent in your current directory against the local API. Arguments are passed through unchanged.

```bash
export PATH="$HOME/Developer/00.personal/local-ai-lab/bin:$PATH"   # add to your shell rc yourself if you want it permanent
cd ~/some/private-repo
claude-local                      # interactive
claude-local -p "explain src/foo.ts"
codex-local exec "add tests for utils.py"
opencode-local run "fix the failing test"
```
- **Engine start:** if the API is down, the wrapper runs `make start`, which keeps the GPU safety checks (other GPU apps, low VRAM).
- **Model id:** read from `/v1/models`, so it follows whichever engine and model `.env` selects.
- **Isolation:** each agent gets its own config, login and history directory, `~/.local/state/local-ai-lab/agents/<agent>` (override with `LOCAL_AGENT_HOME`). Your normal Claude Code, Codex and OpenCode setup is never read or modified, which also means your usual plugins, hooks and settings are not loaded. Interactive Claude Code shows its first-run setup once in that directory.
- **Key handling:** the API key goes only into the agent's environment, never on the command line or into a config file.
- **Verified 2026-12-13:** all three wrappers completed agent task A (above), including auto-starting a stopped engine.

The manual configs below are for wiring the local model into your normal agent setup instead.

## Claude Code
```bash
ANTHROPIC_BASE_URL=http://127.0.0.1:18080 \
ANTHROPIC_AUTH_TOKEN="$(grep ^LOCAL_API_KEY= ~/Developer/00.personal/local-ai-lab/.env | cut -d= -f2)" \
ANTHROPIC_MODEL=<model id> ANTHROPIC_SMALL_FAST_MODEL=<model id> ANTHROPIC_DEFAULT_HAIKU_MODEL=<model id> \
CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
claude
```
Limitations: Claude Code sends long system prompts and many tool definitions. Use llama.cpp with `make profile P=llamacpp-iq4xs-32k` (32K measured fine; 64K works but prefill takes about 70 s). LAMQ at ~4 tok/s is too slow for agent loops.

## OpenCode (`opencode.json`)
```json
{
  "provider": {
    "local-ai-lab": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "local-ai-lab",
      "options": { "baseURL": "http://127.0.0.1:18080/v1", "apiKey": "{env:LOCAL_AI_LAB_KEY}" },
      "models": { "<model id>": { "name": "Qwen4-35B-A3B (local)", "tool_call": true } }
    }
  }
}
```

## Codex CLI (`~/.codex/config.toml`, both engines)
```toml
[model_providers.local-ai-lab]
name = "local-ai-lab"
base_url = "http://127.0.0.1:18080/v1"
env_key = "LOCAL_AI_LAB_KEY"
wire_api = "responses"

[profiles.local]
model_provider = "local-ai-lab"
model = "<model id>"
```

## Hermes / OpenClaw / Unimatrix / other OpenAI-compatible agents
Set the OpenAI base URL, key and model id from the table above. For a Dockerized agent add the lab network to that project rather than publishing new ports:
```yaml
services:
  hermes:
    networks: [default, local-ai-lab]
    environment:
      OPENAI_BASE_URL: http://inference:8080/v1
      OPENAI_API_KEY: ${LOCAL_AI_LAB_KEY}
networks:
  local-ai-lab:
    external: true
    name: local-ai-lab_default
```
The network exists only while the lab has been started at least once (compose creates it), and survives `make stop`.

## Custom TypeScript agent
```ts
import OpenAI from "openai";
const client = new OpenAI({ baseURL: "http://127.0.0.1:18080/v1", apiKey: process.env.LOCAL_AI_LAB_KEY });
const stream = await client.chat.completions.create({
  model: (await client.models.list()).data[0].id,
  messages: [{ role: "user", content: "Hello" }],
  stream: true,
});
for await (const chunk of stream) process.stdout.write(chunk.choices[0]?.delta?.content ?? "");
```
Swapping engines needs no code change: same URL, key and discovery via `/v1/models`.
