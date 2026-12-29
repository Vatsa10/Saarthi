#!/usr/bin/env python3
"""Compares runs on the tasks they share: compare.py <run> <run> ... Seconds are model and tools only, without the recorder."""
import json, sys
from pathlib import Path

here = Path(__file__).resolve().parent
rows = [json.loads(l) for l in (here / "results.jsonl").read_text().splitlines()]
runs = [{r["task"]: r for r in rows if r["run"] == name} for name in sys.argv[1:]]
shared = [t for t in runs[0] if all(t in r for r in runs)]


def app(r):
    e = [json.loads(l) for l in (here / "runs" / r["run"] / r["folder"] / "trajectory.jsonl").read_text().splitlines()]
    return tuple(sum(x["ms"] for x in e if x["event"] == k) / 1000 for k in ("response", "tool"))


for t in shared:
    print("%-16s" % t + "  ".join("%5.0f s %2d %-5s" % (sum(app(r[t])), r[t]["steps"], r[t]["verdict"]) for r in runs))
for name, r in zip(sys.argv[1:], runs):
    m, t = (sum(x) for x in zip(*(app(r[i]) for i in shared)))
    print("%s: %d/%d passed, %d s in the app (model %d, tools %d), %d steps, $%.2f" % (
        name, sum(r[i]["verdict"] == "pass" for i in shared), len(shared), m + t, m, t, sum(r[i]["steps"] for i in shared), sum(r[i]["cost"] or 0 for i in shared)))
