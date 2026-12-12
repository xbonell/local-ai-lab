#!/usr/bin/env python3
"""Download one catalogued model at its pinned revision.

Usage: download.py MODEL_ID [--plan]
  --plan  print repo / revision / size / free space and exit (no download)

LAMQ packs go to the HF cache volume (/data/hf); GGUF files go to the gguf
volume (/models/<repo>/<include>/...). Re-running is a no-op for files that
are already complete (huggingface_hub verifies and skips them).
"""
import argparse
import shutil
import sys
from pathlib import Path

import yaml
from huggingface_hub import HfApi, snapshot_download

CATALOGUE = Path("/work/config/models.yaml")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("model")
    ap.add_argument("--plan", action="store_true")
    a = ap.parse_args()

    models = yaml.safe_load(CATALOGUE.read_text())["models"]
    if a.model not in models:
        print(f"unknown model {a.model!r}. Known: {', '.join(models)}", file=sys.stderr)
        return 2
    m = models[a.model]
    kind, repo, rev = m["kind"], m["repo"], m["revision"]
    target = Path("/data/hf") if kind == "lamq" else Path("/models") / repo
    patterns = [f"{m['include']}/*"] if kind == "gguf" else None

    info = HfApi().model_info(repo, revision=rev, files_metadata=True)
    files = [s for s in info.siblings if patterns is None or s.rfilename.startswith(m["include"] + "/")]
    size = sum((s.size or 0) for s in files)
    probe = target
    while not probe.exists():
        probe = probe.parent
    free = shutil.disk_usage(probe).free
    print(f"model     : {a.model} ({kind})")
    print(f"repo      : {repo}")
    print(f"revision  : {info.sha}")
    print(f"files     : {len(files)}  download size: {size/1e9:.2f} GB")
    print(f"free space: {free/1e9:.1f} GB at {target}")
    if info.sha != rev:
        print(f"ERROR: Hub resolved {info.sha}, catalogue pins {rev}", file=sys.stderr)
        return 3
    if size > free * 0.95:
        print("ERROR: not enough free space", file=sys.stderr)
        return 4
    if a.plan:
        return 0

    if kind == "lamq":
        path = snapshot_download(repo_id=repo, revision=rev)
    else:
        target.mkdir(parents=True, exist_ok=True)
        path = snapshot_download(repo_id=repo, revision=rev, allow_patterns=patterns, local_dir=str(target))
    print(f"done: {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
