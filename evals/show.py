#!/usr/bin/env python3
"""Prints a trajectory: show.py <run folder>/<task folder> [result characters]"""
import json, sys
n = int(sys.argv[2]) if len(sys.argv) > 2 else 160
for l in open(sys.argv[1] + "/trajectory.jsonl"):
    e = json.loads(l)
    if e["event"] == "response":
        u = e["usage"]
        print("R%d %.1fs in=%d write=%d read=%d out=%d %s" % (e["step"], e["ms"] / 1000, u["input"], u["cacheWrite"], u["cacheRead"], u["output"], e["text"][:n]))
    elif e["event"] == "tool":
        print("  %d %.1fs %s %s -> %s%d chars | %s" % (e["step"], e["ms"] / 1000, e["name"], json.dumps(e["input"], ensure_ascii=False)[:160], "ERR " if e["error"] else "", e["resultChars"], e["result"][:n].replace("\n", " / ")))
    else:
        print("  [%s] %s" % (e["event"], e["what"]))
