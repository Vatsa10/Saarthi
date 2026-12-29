#!/usr/bin/env python3
"""Numbers of one or more runs from results.jsonl: stats.py <run folder name>... Only non-blocked tasks count."""
import json, statistics, sys
from pathlib import Path

rows = [json.loads(l) for l in (Path(__file__).resolve().parent / "results.jsonl").read_text().splitlines()]
for run in sys.argv[1:]:
    x = [r for r in rows if r["run"] == run and r["verdict"] not in ("blocked", "error")]
    med = lambda k: statistics.median(r[k] for r in x)
    print("%s: %d/%d passed, median %g steps, %s tokens, %.2f s/step, $%.3f; total %s tokens" % (
        run, sum(r["verdict"] == "pass" for r in x), len(x), med("steps"), format(int(med("tokens")), ","),
        sum(r["seconds"] for r in x) / max(sum(r["steps"] for r in x), 1), med("cost"), format(sum(r["tokens"] for r in x), ",")))
    for r in x:
        if r["verdict"] != "pass":
            print("  not passed:", r["task"], r["category"], r["reason"][:160])
