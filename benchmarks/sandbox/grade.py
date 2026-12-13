"""Run every /w/<id>.py in a subprocess with a timeout; print one JSON line per file.

Executed inside the sandbox container only. Exit code 0 means all asserts passed.
"""
import json
import pathlib
import subprocess
import sys

timeout = float(sys.argv[1]) if len(sys.argv) > 1 else 30
for f in sorted(pathlib.Path("/w").glob("*.py")):
    try:
        p = subprocess.run([sys.executable, str(f)], capture_output=True, text=True, timeout=timeout, cwd="/tmp")
        ok, code, err = p.returncode == 0, p.returncode, (p.stderr or p.stdout)[-300:]
    except subprocess.TimeoutExpired:
        ok, code, err = False, -1, f"timeout {timeout}s"
    print(json.dumps({"id": f.stem, "passed": ok, "exit": code, "error": "" if ok else err}), flush=True)
