#!/usr/bin/env bash
# API smoke tests against the running engine. Exit 1 on any failure.
source "$(dirname "$0")/../../scripts/lib.sh"
load_env
U=$(api_url); K="Authorization: Bearer $LOCAL_API_KEY"; rc=0
t() { local name=$1; shift; local out; if out=$("$@" 2>&1); then ok "$name"; else fail "$name: ${out:0:300}"; rc=1; fi; }
json() { python3 -I -c "import json,sys; d=json.load(sys.stdin); $1"; }

t "GET /health (with key)"     curl -fsS -m 10 -H "$K" "$U/health"
t "auth required (401 w/o key)" bash -c "[[ \$(curl -s -o /dev/null -w '%{http_code}' -m 10 '$U/v1/models') =~ ^40[13]$ ]]"
MODEL=$(curl -fsS -m 10 -H "$K" "$U/v1/models" | json 'print(d["data"][0]["id"])') || { fail "GET /v1/models"; exit 1; }
ok "GET /v1/models -> $MODEL"

body='{"model":"'"$MODEL"'","messages":[{"role":"system","content":"Answer with a single number."},{"role":"user","content":"What is 17 times 23?"}],"max_tokens":512,"temperature":0,"reasoning_effort":"low"}'
t "POST /v1/chat/completions" bash -c "curl -fsS -m 600 -H '$K' -H 'Content-Type: application/json' -d '$body' '$U/v1/chat/completions' | python3 -I -c 'import json,sys; d=json.load(sys.stdin); c=d[\"choices\"][0][\"message\"][\"content\"] or \"\"; print(c[:120]); sys.exit(0 if \"391\" in c else 1)'"

sbody=${body/\"temperature\":0/\"temperature\":0,\"stream\":true}
t "streaming chat (SSE)" bash -c "curl -fsSN -m 600 -H '$K' -H 'Content-Type: application/json' -d '$sbody' '$U/v1/chat/completions' | grep -c '^data:' | awk '{exit !(\$1>2)}'"

mbody='{"model":"'"$MODEL"'","max_tokens":512,"system":"Answer with a single number.","messages":[{"role":"user","content":"What is 12 plus 30?"}]}'
t "POST /v1/messages (Anthropic)" bash -c "curl -fsS -m 600 -H 'x-api-key: $LOCAL_API_KEY' -H 'anthropic-version: 2023-06-01' -H 'Content-Type: application/json' -d '$mbody' '$U/v1/messages' | python3 -I -c 'import json,sys; d=json.load(sys.stdin); txt=\"\".join(b.get(\"text\",\"\") for b in d[\"content\"]); print(txt[:120]); sys.exit(0 if \"42\" in txt else 1)'"

t "web UI served at /" bash -c "curl -fsS --compressed -m 10 '$U/' | grep -qi '<html'"
exit $rc
