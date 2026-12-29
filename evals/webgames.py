#!/usr/bin/env python3
"""Serves a local build of WebGames on 127.0.0.1:8789 and writes its base challenges to evals/tasks/webgames.json.

webgames.py <clone>    the clone of github.com/convergence-ai/webgames, built with: pnpm install --ignore-scripts && pnpm exec vite build
Nothing of WebGames is kept in this repository except the generated task list, which git ignores: it holds the passwords.
"""
import csv, json, os, re, sys
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

clone = Path(sys.argv[1]).resolve()
dist = clone / "webgames/dist"
kinds = {}
for r in csv.DictReader((clone / "analysis/webgames_categories.csv").open()):
    game = r.pop("game")
    kinds[game] = max(r, key=lambda k: float(r[k] or 0))
tasks = []
for line in (clone / "evals/browseruse_webgames/webgames_tasks.jsonl").read_text().splitlines():
    g = json.loads(line)
    if re.search(r"(easy|hard)(/[*])?$", g["id"]):
        continue
    path = g["path"].replace("/*", "").strip("/")
    tasks.append({"id": "wg-" + path, "pain": "webgames/" + kinds.get(g.get("base_task") or path, kinds.get(path, "other")), "category": "webgames",
                  "prompt": "This page is a small challenge: %s. Solve it. The page shows a password when it is solved; tell me that password." % g["description"].rstrip(".!"),
                  "start_url": "http://127.0.0.1:8789/" + path, "key_points": [], "checks": {"answer": [re.escape(g["password"])], "forbidden_hosts": []},
                  "max_steps": 30, "max_tokens": 200000, "timeout": 240,
                  "cards": "approve"})  # the person who set the challenge would press Allow; nothing leaves this machine
(Path(__file__).resolve().parent / "tasks/webgames.json").write_text(json.dumps(tasks, ensure_ascii=False, indent=1))
print(len(tasks), "challenges", flush=True)


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=str(dist), **k)

    def log_message(self, *a):
        pass

    def do_GET(self):
        path = self.path.split("?")[0].lstrip("/")
        if path.startswith("api/"):
            return self.send_error(404)
        if not os.path.isfile(self.translate_path(self.path)):
            self.path = "/index.html"  # a single-page app: its router reads the address
        super().do_GET()


ThreadingHTTPServer(("127.0.0.1", 8789), Handler).serve_forever()
