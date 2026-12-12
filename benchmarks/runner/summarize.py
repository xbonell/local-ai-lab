#!/usr/bin/env python3
"""Summarize benchmark runs.

summarize.py <run-dir>                       -> <run-dir>/summary.json + summary.md
summarize.py --report <results-dir> <out>    -> <out>/<date>.md comparing all runs
All numbers come from the run's own files (requests.jsonl, samples.csv,
code_results.jsonl, meta.json). Nothing is estimated.
"""
import csv
import json
import statistics as st
import sys
import time
from pathlib import Path


def _f(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def med(xs):
    xs = [x for x in xs if x is not None]
    return round(st.median(xs), 2) if xs else None


def summarize(run: Path) -> dict:
    meta = json.loads((run / "meta.json").read_text())
    reqs = [json.loads(l) for l in (run / "requests.jsonl").read_text().splitlines() if l.strip()]
    code = {}
    if (run / "code_results.jsonl").exists():
        for l in (run / "code_results.jsonl").read_text().splitlines():
            if l.strip():
                d = json.loads(l); code[d["id"]] = d["passed"]
    for r in reqs:
        if r["id"] in code:
            r["passed"] = code[r["id"]]

    samples = []
    if (run / "samples.csv").exists():
        with (run / "samples.csv").open() as f:
            samples = list(csv.DictReader(f))
    col = lambda k: [v for v in (_f(s.get(k)) for s in samples) if v is not None]

    perf = [r for r in reqs if r.get("category") == "perf" and r.get("ok")]
    warm = [r for r in perf if r.get("rep", 0) > 0] or perf
    quality = [r for r in reqs if r.get("category") != "perf"]
    s = {
        "run": meta["run"], "engine": meta["engine"], "label": meta["label"], "model": meta.get("model"),
        "context_size": meta.get("context_size"),
        "load_s": (meta.get("last_start") or {}).get("load_s"),
        "requests": len(reqs), "failed_requests": sum(1 for r in reqs if not r.get("ok")),
        "ttft_s_cold": med([r.get("ttft_s") for r in perf if r.get("rep") == 0]),
        "ttft_s_warm": med([r.get("ttft_s") for r in warm]),
        "decode_tps_warm": med([r.get("decode_tps") for r in warm]),
        "decode_tps_cold": med([r.get("decode_tps") for r in perf if r.get("rep") == 0]),
        # Cold rep only: warm reps may hit the engine's prefix cache (llama.cpp) and are not prefill speed.
        "prompt_tps_cold": med([((r.get("server_timings") or {}).get("prompt_per_second") or r.get("prompt_tps"))
                                for r in perf if r.get("rep") == 0 and (r.get("prompt_tokens") or 0) > 500]),
        "vram_peak_mib": max(col("vram_used_mib"), default=None),
        "vram_avg_mib": round(st.mean(col("vram_used_mib")), 0) if col("vram_used_mib") else None,
        "container_mem_peak_mib": max(col("ctr_mem_mib"), default=None),
        "host_mem_used_peak_mib": max(col("host_mem_used_mib"), default=None),
        "gpu_util_avg": round(st.mean(col("gpu_util")), 1) if col("gpu_util") else None,
        "ctr_cpu_avg_pct": round(st.mean(col("ctr_cpu_pct")), 1) if col("ctr_cpu_pct") else None,
        "gpu_temp_peak_c": max(col("gpu_temp_c"), default=None),
        "gpu_power_peak_w": max(col("gpu_power_w"), default=None),
        "disk_read_total_mb": round(sum(col("disk_read_mb")), 0) if samples else None,
        "disk_read_peak_mb_s": max(col("disk_read_mb"), default=None),
        "quality_pass": sum(1 for r in quality if r.get("passed") is True),
        "quality_total": sum(1 for r in quality if r.get("passed") is not None),
        "by_case": {r["id"]: r.get("passed") for r in quality},
    }
    (run / "summary.json").write_text(json.dumps(s, indent=2))
    lines = [f"# {s['run']}", "", "Measured on this machine. `cold` = first repetition, `warm` = later ones.", "",
             "| metric | value |", "|---|---|"]
    lines += [f"| {k} | {v} |" for k, v in s.items() if k != "by_case"]
    lines += ["", "| case | passed |", "|---|---|"] + [f"| {k} | {v} |" for k, v in s["by_case"].items()]
    (run / "summary.md").write_text("\n".join(lines) + "\n")
    return s


def report(results: Path, out: Path):
    rows = []
    for run in sorted(p for p in results.iterdir() if p.is_dir() and (p / "requests.jsonl").exists()):
        try:
            rows.append(summarize(run))
        except Exception as e:  # keep going; note broken runs
            print(f"skip {run.name}: {e}", file=sys.stderr)
    cols = ["run", "engine", "label", "context_size", "load_s", "ttft_s_cold", "prompt_tps_cold", "decode_tps_warm",
            "vram_peak_mib", "host_mem_used_peak_mib", "disk_read_total_mb", "gpu_util_avg", "gpu_power_peak_w",
            "failed_requests", "quality_pass", "quality_total"]
    md = [f"# Benchmark report — {time.strftime('%Y-%m-%d %H:%M %Z')}", "",
          "All values measured by scripts/benchmark.sh on this workstation; see each run's summary.md.", "",
          "| " + " | ".join(cols) + " |", "|" + "---|" * len(cols)]
    md += ["| " + " | ".join(str(r.get(c)) for c in cols) + " |" for r in rows]
    out.mkdir(parents=True, exist_ok=True)
    path = out / f"{time.strftime('%Y-%m-%d')}.md"
    path.write_text("\n".join(md) + "\n")
    (out / "all-runs.json").write_text(json.dumps(rows, indent=2))
    print(f"wrote {path}")


if __name__ == "__main__":
    if sys.argv[1] == "--report":
        report(Path(sys.argv[2]), Path(sys.argv[3]))
    else:
        s = summarize(Path(sys.argv[1]))
        print(json.dumps({k: v for k, v in s.items() if k != "by_case"}, indent=1))
