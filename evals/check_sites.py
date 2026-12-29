#!/usr/bin/env python3
"""Opens each site of a suite once in the app, without the agent, and saves a screenshot to evals/runs/sites/."""
import json, subprocess, sys, time
from pathlib import Path
from urllib.parse import urlparse

DEVICE = "iPhone 18 Pro"
ROOT = Path(__file__).resolve().parent
out = ROOT / "runs/sites"
out.mkdir(parents=True, exist_ok=True)
seen, only = set(), sys.argv[1:]
for suite in ("dev", "holdout", "hard"):
    for t in json.loads((ROOT / "tasks" / (suite + ".json")).read_text()):
        if "same_as" in t:
            continue
        for u in [t["start_url"]] + ["https://www.%s/" % s for s in t["sites"][1:]]:
            host = urlparse(u).hostname
            if host in seen or (only and not any(o in host for o in only)):
                continue
            seen.add(host)
            subprocess.run(["xcrun", "simctl", "launch", "--terminate-running-process", DEVICE, "com.yourname.Saarthi", "-startURL", u], capture_output=True)
            time.sleep(8)
            subprocess.run(["xcrun", "simctl", "io", DEVICE, "screenshot", str(out / (host + ".png"))], capture_output=True)
            print(host, flush=True)
