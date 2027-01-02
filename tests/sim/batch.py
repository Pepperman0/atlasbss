"""Runs many accounts next to each other: python3 tests/sim/batch.py OUT DAYS SEEDS "Tad Alt" "Blue Main" [key=value ...]"""
import json, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

out, days, seeds = sys.argv[1], sys.argv[2], int(sys.argv[3])
targets = [a for a in sys.argv[4:] if "=" not in a]
extra = [a for a in sys.argv[4:] if "=" in a]
done = set()
if os.path.exists(out):
    done = {(r["Target"], r["Seed"]) for r in map(json.loads, open(out))}


def run(job):
    target, seed = job
    p = subprocess.run(["lune", "run", "tests/sim/run.luau", target, str(seed), days, "json", *extra], capture_output=True, text=True)
    lines = [l for l in p.stdout.splitlines() if l.startswith("{")]
    return lines[-1] if lines else json.dumps({"Target": target, "Seed": seed, "Crash": (p.stderr or p.stdout)[-400:]})


jobs = [(t, s) for s in range(1, seeds + 1) for t in targets if (t, s) not in done]
with ThreadPoolExecutor(max_workers=os.cpu_count() or 2) as pool, open(out, "a") as f:
    for line in pool.map(run, jobs):
        f.write(line + "\n")
        f.flush()
