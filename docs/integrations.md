# Client integrations (examples only — nothing here is installed or modified)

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

## Claude Code
```bash
ANTHROPIC_BASE_URL=http://127.0.0.1:18080 \
ANTHROPIC_AUTH_TOKEN="$(grep ^LOCAL_API_KEY= ~/Developer/00.personal/local-ai-lab/.env | cut -d= -f2)" \
ANTHROPIC_MODEL=<model id> ANTHROPIC_SMALL_FAST_MODEL=<model id> \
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
      "models": { "<model id>": { "name": "Qwen4-35B-A3B (local)" } }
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
Set the OpenAI base URL, key and model id from the table above. For a Dockerized agent (for example the existing `helm-hermes` container) add the lab network to that project rather than publishing new ports:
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
