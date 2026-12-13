#!/usr/bin/env python3
"""HumanEval+ (evalplus/humanevalplus) generation for the local API.

  humaneval.py fetch                       download the pinned dataset
  humaneval.py gen --base-url URL --out D  query the model, write D/code/<id>.py (program + tests)
  humaneval.py canonical --out D           write reference solutions (harness self-check)
  humaneval.py summarize --out D           merge D/generations.jsonl + D/grades.jsonl -> D/summary.json

Programs are only written here; they are executed by benchmarks/sandbox/grade.py
inside a network-less container (scripts/eval-humaneval.sh).
"""
import argparse
import json
import pathlib
import re
import statistics
import sys
import time

import httpx

REPO, REVISION, FILE = "evalplus/humanevalplus", "d32357cf319e50e9c8d8dab5ea876c72b0fd321b", "test.jsonl"
DATA = pathlib.Path("/work/benchmarks/data/humanevalplus")
# The dataset's own test for HumanEval/32 crashes on the reference solution
# (`_poly(*candidate(*inp), inp)` unpacks a float), so it is excluded from scoring.
EXCLUDED = {"HumanEval_32"}
INSTRUCTION = ("Complete the following Python function. Reply with the complete function "
               "(including the signature and any imports it needs) in a single ```python code block. "
               "Do not include tests or example usage.\n\n")


def load():
    f = DATA / FILE
    if not f.exists():
        sys.exit(f"missing {f}: run `humaneval.py fetch`")
    return [json.loads(line) for line in f.open()]


def safe_id(task_id):
    return task_id.replace("/", "_")


def program(row, body):
    return f"{body}\n\n{row['test']}\n\ncheck({row['entry_point']})\n"


def extract(text, row):
    blocks = re.findall(r"```(?:python|py)?\s*\n(.*?)```", text, re.S)
    code = max(blocks, key=len) if blocks else text
    if f"def {row['entry_point']}" not in code:  # model returned only the body
        code = row["prompt"] + code
    else:  # keep helper imports/defs from the prompt header (typing, etc.)
        header = row["prompt"].split(f"def {row['entry_point']}")[0]
        code = header + "\n" + code
    return code


def api_key():
    return pathlib.Path("/run/secrets/api_key").read_text().strip()


def cmd_fetch(_):
    from huggingface_hub import hf_hub_download
    p = hf_hub_download(REPO, FILE, repo_type="dataset", revision=REVISION, local_dir=str(DATA))
    print(f"{REPO}@{REVISION} -> {p} ({len(load())} problems)")


def cmd_canonical(a):
    out = pathlib.Path(a.out) / "code"
    out.mkdir(parents=True, exist_ok=True)
    for row in load():
        (out / f"{safe_id(row['task_id'])}.py").write_text(program(row, row["prompt"] + row["canonical_solution"]))
    print(f"wrote {len(list(out.glob('*.py')))} reference programs")


def cmd_gen(a):
    rows = load()[: a.limit or None]
    out = pathlib.Path(a.out)
    (out / "code").mkdir(parents=True, exist_ok=True)
    gens = out / "generations.jsonl"
    done = {json.loads(l)["id"] for l in gens.open()} if gens.exists() else set()  # resumable
    hdr = {"Authorization": f"Bearer {api_key()}"}
    with httpx.Client(timeout=1800) as c:
        model = c.get(f"{a.base_url}/v1/models", headers=hdr).json()["data"][0]["id"]
        for i, row in enumerate(rows, 1):
            tid = safe_id(row["task_id"])
            if tid in done:
                continue
            body = {"model": model, "temperature": 0, "seed": 1234, "max_tokens": a.max_tokens,
                    "messages": [{"role": "user", "content": INSTRUCTION + row["prompt"]}]}
            if a.reasoning_effort:
                body["reasoning_effort"] = a.reasoning_effort
            t0 = time.monotonic()
            try:
                r = c.post(f"{a.base_url}/v1/chat/completions", json=body, headers=hdr)
                r.raise_for_status()
                d = r.json()
                text = d["choices"][0]["message"].get("content") or ""
                rec = {"id": tid, "ok": True, "seconds": round(time.monotonic() - t0, 2),
                       "finish": d["choices"][0].get("finish_reason"), "usage": d.get("usage"),
                       "timings": d.get("timings")}
            except Exception as e:  # noqa: BLE001 - record and continue
                text, rec = "", {"id": tid, "ok": False, "error": str(e)[:300]}
            (out / "code" / f"{tid}.py").write_text(program(row, extract(text, row)))
            rec["response"] = text
            with gens.open("a") as g:
                g.write(json.dumps(rec) + "\n")
            print(f"[{i}/{len(rows)}] {tid} {rec.get('seconds', 'ERR')}s {rec.get('finish', '')}", flush=True)


def cmd_summarize(a):
    out = pathlib.Path(a.out)
    gens = [json.loads(l) for l in (out / "generations.jsonl").open()] if (out / "generations.jsonl").exists() else []
    grades = [g for g in (json.loads(l) for l in (out / "grades.jsonl").open()) if g["id"] not in EXCLUDED]
    meta = json.loads((out / "meta.json").read_text()) if (out / "meta.json").exists() else {}
    passed = sum(g["passed"] for g in grades)
    tps = [g["timings"]["predicted_per_second"] for g in gens if g.get("timings")]
    acc = [g["timings"]["draft_n_accepted"] / g["timings"]["draft_n"] for g in gens
           if g.get("timings") and g["timings"].get("draft_n")]
    s = {**meta, "problems": len(grades), "excluded": sorted(EXCLUDED), "passed": passed,
         "pass_at_1": round(passed / len(grades), 4) if grades else None,
         "timeouts": sum(g["exit"] == -1 for g in grades),
         "api_errors": sum(not g["ok"] for g in gens),
         "truncated": sum(g.get("finish") == "length" for g in gens),
         "wall_seconds": round(sum(g.get("seconds", 0) for g in gens), 1),
         "decode_tps_median": round(statistics.median(tps), 1) if tps else None,
         "draft_acceptance_median": round(statistics.median(acc), 3) if acc else None,
         "completion_tokens_total": sum((g.get("usage") or {}).get("completion_tokens", 0) for g in gens),
         "failed_ids": [g["id"] for g in grades if not g["passed"]]}
    (out / "summary.json").write_text(json.dumps(s, indent=1))
    print(json.dumps({k: v for k, v in s.items() if k != "failed_ids"}, indent=1))


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("fetch")
    for name in ("gen", "canonical", "summarize"):
        p = sub.add_parser(name)
        p.add_argument("--out", required=True)
        if name == "gen":
            p.add_argument("--base-url", required=True)
            p.add_argument("--max-tokens", type=int, default=4096)
            p.add_argument("--reasoning-effort", default="low")
            p.add_argument("--limit", type=int, default=0)
    a = ap.parse_args()
    {"fetch": cmd_fetch, "gen": cmd_gen, "canonical": cmd_canonical, "summarize": cmd_summarize}[a.cmd](a)


if __name__ == "__main__":
    main()
