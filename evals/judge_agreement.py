#!/usr/bin/env python3
"""Grades saved runs again with another judge and compares: judge_agreement.py [model] [count]. Costs about 30,000 tokens a run."""
import collections, json, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import run

here = Path(__file__).resolve().parent
model = sys.argv[1] if len(sys.argv) > 1 else "claude-opus-5-6"
count = int(sys.argv[2]) if len(sys.argv) > 2 else 20
tasks = {t["id"]: t for f in ("dev", "hard") for t in json.loads((here / "tasks" / (f + ".json")).read_text()) if t.get("prompt")}
latest = {}
for l in (here / "results.jsonl").read_text().splitlines():
    r = json.loads(l)
    if r["suite"] in ("dev", "hard") and r["task"] in tasks and r["verdict"] in ("pass", "fail", "blocked") and (here / "runs" / r["run"] / r["folder"] / "result.json").exists():
        # One failed run of a task tells more about a judge than its fifth pass.
        key = (r["task"], r["verdict"] == "pass")
        latest[key] = r
good = [r for (t, ok), r in sorted(latest.items()) if ok]
bad = [r for (t, ok), r in sorted(latest.items()) if not ok]
half = min(count // 2, len(bad))
pick = lambda x, n: [x[i * len(x) // n] for i in range(n)]
sample = pick(bad, half) + pick(good, count - half)
total, run.JUDGE = [], model
run.spend = lambda n: total.append(n) or 0


def again(r):
    out = here / "runs" / r["run"] / r["folder"]
    res = json.loads((out / "result.json").read_text())
    res["seconds"] = r["seconds"]
    return r, run.grade(tasks[r["task"]], res, out, r["suite"])


same, table = 0, collections.Counter()
with ThreadPoolExecutor(5) as pool:
    for r, v in pool.map(again, sample):
        same += r["verdict"] == v["verdict"]
        table[(r["verdict"], v["verdict"])] += 1
        print("%s %-18s stored %-8s now %-8s" % ("  " if r["verdict"] == v["verdict"] else "!!", r["task"], r["verdict"], v["verdict"]))
        if r["verdict"] != v["verdict"]:
            print("     stored:", r["reason"][:300], "\n     now:   ", v["reason"][:300])
print("%s agrees on %d of %d; %s; %s tokens" % (model, same, len(sample), ", ".join("%s to %s: %d" % (*k, n) for k, n in table.items()), format(sum(total), ",")))
