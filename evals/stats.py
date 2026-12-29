#!/usr/bin/env python3
"""Numbers of one or more runs from results.jsonl: stats.py <run folder name>... Only non-blocked tasks count."""
import json, statistics, sys
from pathlib import Path

rows = [json.loads(l) for l in (Path(__file__).resolve().parent / "results.jsonl").read_text().splitlines()]
def profile(rows):
    """Where the seconds of the runs went, from the trajectories."""
    parts, total, steps = {}, 0, 0
    for r in rows:
        f = Path(__file__).resolve().parent / "runs" / r["run"] / r["folder"] / "trajectory.jsonl"
        if not f.exists():
            continue
        total, steps = total + r["seconds"], steps + r["steps"]
        for l in f.read_text().splitlines():
            e = json.loads(l)
            if e["event"] == "response":
                parts["model"] = parts.get("model", 0) + e["ms"]
            elif e["event"] == "tool":
                own = e["ms"]
                for k, v in (e.get("parts") or {}).items():
                    parts[k] = parts.get(k, 0) + v
                    own -= v
                k = {"wait": "asked wait", "screenshot": "screenshot", "zoom": "screenshot"}.get(e["input"].get("action"), "rest of tools")
                parts[k] = parts.get(k, 0) + own
    parts["outside calls"] = total * 1000 - sum(parts.values())
    if rows and all(r.get("app_seconds") for r in rows):
        print("  %d s in the app, without the recorder's closing work" % sum(r["app_seconds"] for r in rows))
    print("  %d s, %d steps, %.2f s/step: " % (total, steps, total / max(steps, 1)) +
          ", ".join("%s %d s (%d%%)" % (k, v / 1000, 100 * v / 1000 / max(total, 1)) for k, v in sorted(parts.items(), key=lambda p: -p[1])))


for run in sys.argv[1:]:
    x = [r for r in rows if r["run"] == run and r["verdict"] not in ("blocked", "error")]
    med = lambda k: statistics.median(r[k] for r in x)
    print("%s: %d/%d passed, median %g steps, %s tokens, %.2f s/step, $%.3f; total %s tokens" % (
        run, sum(r["verdict"] == "pass" for r in x), len(x), med("steps"), format(int(med("tokens")), ","),
        sum(r["seconds"] for r in x) / max(sum(r["steps"] for r in x), 1), med("cost"), format(sum(r["tokens"] for r in x), ",")))
    for r in x:
        if r["verdict"] != "pass":
            print("  not passed:", r["task"], r["category"], r["reason"][:160])
    profile(x)
