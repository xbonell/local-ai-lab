#!/usr/bin/env python3
"""Benchmark client for an OpenAI-compatible local server.

Runs inside the `tools` container (no GPU, no Docker socket). Measures per
request: time to first token (content or reasoning), prompt tokens, completion
tokens, decode tokens/s, and checks quality assertions. Code tasks are NOT
executed here: their extracted code is written to <out>/code/ and executed by
scripts/benchmark.sh in network-less sandbox containers.

Usage:
  bench.py --base-url http://lamq:8080 --out /work/benchmarks/results/<run> \
           --suite perf|quality|all --context 4096
"""
import argparse
import json
import os
import random
import re
import sys
import time
from pathlib import Path

import httpx

PROMPTS = Path("/work/benchmarks/prompts")


def api_key() -> str:
    return Path("/run/secrets/api_key").read_text().strip()


def stream_chat(client, base, model, messages, max_tokens, extra=None, timeout=1800):
    body = {"model": model, "messages": messages, "max_tokens": max_tokens, "stream": True,
            "temperature": 0, "seed": 1234, "stream_options": {"include_usage": True}}
    body.update(extra or {})
    t0 = time.perf_counter()
    t_first = None
    content, reasoning, tool_calls = [], [], {}
    chunks = 0
    usage, timings, finish = None, None, None
    with client.stream("POST", f"{base}/v1/chat/completions", json=body, timeout=timeout) as r:
        if r.status_code != 200:
            return {"ok": False, "error": f"HTTP {r.status_code}: {r.read().decode(errors='replace')[:300]}",
                    "elapsed_s": time.perf_counter() - t0}
        for line in r.iter_lines():
            if not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if data == "[DONE]":
                break
            try:
                ev = json.loads(data)
            except json.JSONDecodeError:
                continue
            usage = ev.get("usage") or usage
            timings = ev.get("timings") or timings
            for ch in ev.get("choices") or []:
                d = ch.get("delta") or {}
                piece = d.get("content")
                rpiece = d.get("reasoning_content") or d.get("reasoning")
                if (piece or rpiece or d.get("tool_calls")) and t_first is None:
                    t_first = time.perf_counter()
                if piece:
                    content.append(piece); chunks += 1
                if rpiece:
                    reasoning.append(rpiece); chunks += 1
                for tc in d.get("tool_calls") or []:
                    slot = tool_calls.setdefault(tc.get("index", 0), {"name": "", "arguments": ""})
                    fn = tc.get("function") or {}
                    slot["name"] += fn.get("name") or ""
                    slot["arguments"] += fn.get("arguments") or ""
                    chunks += 1
                finish = ch.get("finish_reason") or finish
    t_end = time.perf_counter()
    ptoks = (usage or {}).get("prompt_tokens")
    ctoks = (usage or {}).get("completion_tokens") or chunks
    ttft = (t_first - t0) if t_first else None
    decode_s = (t_end - t_first) if t_first else None
    res = {
        "ok": True, "elapsed_s": t_end - t0, "ttft_s": ttft,
        "prompt_tokens": ptoks, "completion_tokens": ctoks, "completion_tokens_source": "usage" if usage else "chunks",
        "prompt_tps": (ptoks / ttft) if (ptoks and ttft) else None,
        "decode_tps": ((ctoks - 1) / decode_s) if (decode_s and ctoks and ctoks > 1) else None,
        "finish_reason": finish, "content": "".join(content), "reasoning_chars": len("".join(reasoning)),
        "tool_calls": list(tool_calls.values()),
    }
    if timings:  # llama.cpp native timings (server-measured)
        res["server_timings"] = timings
    return res


def check(case, res):
    """Return (passed: bool|None, detail). None = needs sandbox execution."""
    c = case.get("check", {})
    kind = c.get("type")
    text = res.get("content", "")
    if not res.get("ok"):
        return False, res.get("error")
    if kind == "contains":
        want = c["value"]
        return (want.lower() in text.lower()), f"expects {want!r}"
    if kind == "regex":
        return bool(re.search(c["value"], text, re.S | re.I)), c["value"]
    if kind == "json":
        m = re.search(r"\{.*\}|\[.*\]", text, re.S)
        try:
            obj = json.loads(m.group(0)) if m else None
        except json.JSONDecodeError:
            return False, "invalid JSON"
        if obj is None:
            return False, "no JSON found"
        missing = [k for k in c.get("required_keys", []) if k not in obj]
        return (not missing), f"missing {missing}" if missing else "valid"
    if kind == "tool_call":
        calls = res.get("tool_calls") or []
        if not calls:
            return False, "no tool call"
        ok = calls[0]["name"] == c["name"]
        try:
            args = json.loads(calls[0]["arguments"] or "{}")
        except json.JSONDecodeError:
            return False, f"bad arguments: {calls[0]['arguments'][:100]}"
        for k, v in c.get("args", {}).items():
            ok = ok and str(args.get(k, "")).lower().find(str(v).lower()) >= 0
        return ok, f"{calls[0]['name']}({calls[0]['arguments'][:120]})"
    if kind in ("python_tests", "ts_tests"):
        return None, "sandbox"
    return None, "no check"


def extract_code(text, lang):
    blocks = re.findall(r"```(?:" + lang + r")?[^\n]*\n(.*?)```", text, re.S)
    return max(blocks, key=len) if blocks else text


def needle_case(n_tokens, seed=7):
    rnd = random.Random(seed + n_tokens)
    words = "lattice harbor quiet amber signal orchard copper meadow vector lantern granite tidal".split()
    secret = f"{rnd.randint(1000, 9999)}-{rnd.choice(words).upper()}"
    filler_words = int(n_tokens * 0.70)  # ~1.4 tokens/word headroom for template + answer
    body = [rnd.choice(words) for _ in range(filler_words)]
    pos = rnd.randint(filler_words // 4, 3 * filler_words // 4)
    body.insert(pos, f". The vault access code is {secret}. ")
    return {
        "id": f"needle-{n_tokens}", "category": "long_context", "max_tokens": 256,
        "messages": [{"role": "user", "content": " ".join(body) + "\n\nWhat is the vault access code? Reply with the code only."}],
        "extra": {"reasoning_effort": "none"},
        "check": {"type": "contains", "value": secret},
    }


def load_cases(suite, context):
    cases = []
    if suite in ("perf", "all"):
        cases += [json.loads(l) for l in (PROMPTS / "perf.jsonl").read_text().splitlines() if l.strip()]
    if suite == "needle":
        sizes = sorted({n for n in (2048, 4096, 8192, 16384, 32768, 65536) if n <= context - 512} | {context - 1024})
        return [needle_case(n - 600) for n in sizes if n > 1200]
    if suite in ("quality", "all"):
        cases += [json.loads(l) for l in (PROMPTS / "quality.jsonl").read_text().splitlines() if l.strip()]
        for n in (2048, 4096, 8192, 16384, 32768):
            if n <= context - 512:
                cases.append(needle_case(n - 600))
    return cases


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--base-url", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--suite", default="all", choices=["perf", "quality", "all", "needle"])
    ap.add_argument("--context", type=int, default=4096)
    ap.add_argument("--repeat", type=int, default=2, help="perf cases are repeated (first = cold-ish, rest warm)")
    ap.add_argument("--label", default="")
    ap.add_argument("--reasoning-effort", default=None,
                    help="default reasoning_effort for cases that do not set one (comparability across engines)")
    a = ap.parse_args()

    out = Path(a.out); (out / "code").mkdir(parents=True, exist_ok=True)
    headers = {"Authorization": f"Bearer {api_key()}"}
    client = httpx.Client(headers=headers)
    base = a.base_url.rstrip("/")
    models = client.get(f"{base}/v1/models", timeout=30).json()
    model = models["data"][0]["id"]
    print(f"model: {model}  suite: {a.suite}  context: {a.context}", flush=True)

    rows = []
    for case in load_cases(a.suite, a.context):
        reps = a.repeat if case.get("category") == "perf" else 1
        for rep in range(reps):
            t = time.time()
            try:
                extra = dict(case.get("extra") or {})
                if a.reasoning_effort and "reasoning_effort" not in extra:
                    extra["reasoning_effort"] = a.reasoning_effort
                res = stream_chat(client, base, model, case["messages"], case.get("max_tokens", 512), extra)
            except Exception as e:  # network/timeout -> recorded as failure
                res = {"ok": False, "error": repr(e)[:300]}
            passed, detail = check(case, res)
            if passed is None and case.get("check", {}).get("type") in ("python_tests", "ts_tests"):
                lang, ext = ("python", "py") if case["check"]["type"] == "python_tests" else ("(?:ts|typescript)", "ts")
                code = extract_code(res.get("content", ""), lang)
                (out / "code" / f"{case['id']}.{ext}").write_text(code + "\n\n" + case["check"]["tests"] + "\n")
            row = {k: v for k, v in res.items() if k not in ("content",)}
            row.update(id=case["id"], category=case.get("category"), rep=rep, started=t, passed=passed,
                       check_detail=detail, label=a.label, model=model,
                       content_preview=res.get("content", "")[:400])
            rows.append(row)
            print(f"{case['id']:<24} rep{rep} ok={res.get('ok')} ttft={res.get('ttft_s') or 0:.2f}s "
                  f"decode={res.get('decode_tps') or 0:.1f} tok/s ctoks={res.get('completion_tokens')} pass={passed}",
                  flush=True)
            with (out / "requests.jsonl").open("a") as f:
                f.write(json.dumps(row) + "\n")
    print(f"wrote {out/'requests.jsonl'}")


if __name__ == "__main__":
    sys.exit(main())
