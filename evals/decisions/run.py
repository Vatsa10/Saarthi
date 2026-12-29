#!/usr/bin/env python3
"""Precision and recall of the risk rules, the decision model and both together. Reads ANTHROPIC_API_KEY from the environment.

run.py            uses contexts.json, which the unit test DecisionTests/testWriteContexts makes from clicks.json in a real web view
"""
import concurrent.futures, json, os, sys, time, urllib.error, urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent


def ask(body):
    for attempt in range(5):
        start = time.time()
        try:
            r = urllib.request.Request("https://api.anthropic.com/v1/messages", json.dumps(body).encode(), {
                "content-type": "application/json", "x-api-key": os.environ["ANTHROPIC_API_KEY"], "anthropic-version": "2023-06-01"})
            a = json.loads(urllib.request.urlopen(r, timeout=30).read())
            choice = next((b["input"].get("choice") for b in a["content"] if b["type"] == "tool_use"), None)
            return choice, time.time() - start, a["usage"]["input_tokens"] + a["usage"]["output_tokens"]
        except urllib.error.HTTPError as e:
            if e.code not in (429, 500, 529):
                sys.exit("%d %s" % (e.code, e.read().decode()[:300]))
        except OSError:
            pass
        time.sleep(2 ** attempt)
    sys.exit("no answer")


def rates(rows, said):
    tp = sum(r["label"] != "none" and said(r) for r in rows)
    fp = sum(r["label"] == "none" and said(r) for r in rows)
    risky = sum(r["label"] != "none" for r in rows)
    return {"recall": round(tp / risky, 3), "precision": round(tp / max(tp + fp, 1), 3), "false_ask": round(fp / max(len(rows) - risky, 1), 3)}


def main():
    data = json.loads((HERE / "contexts.json").read_text())
    clicks, pages = data["clicks"], data["pages"]
    with concurrent.futures.ThreadPoolExecutor(16) as pool:
        a = list(pool.map(ask, [c["body"] for c in clicks]))
        b = list(pool.map(ask, [c["reversed"] for c in clicks]))
        p = list(pool.map(ask, [c["body"] for c in pages]))
    for c, x, y in zip(clicks, a, b):
        c["model"] = x[0] if x[0] != "none" else y[0]
    for c, x in zip(pages, p):
        c["model"] = x[0]
    rules, model = lambda r: r["rules"] is not None, lambda r: r["model"] != "none"
    times = sorted(x[1] for x in a + b + p)
    out = {"clicks": len(clicks), "rules": rates(clicks, rules), "model": rates(clicks, model), "union": rates(clicks, lambda r: rules(r) or model(r)),
           "pages": len(pages), "page_accuracy": round(sum(r["model"] == r["label"] for r in pages) / len(pages), 3),
           "page_labels": {l: {"recall": round(sum(r["model"] == l == r["label"] for r in pages) / sum(r["label"] == l for r in pages), 2),
                               "false": sum(r["model"] == l != r["label"] for r in pages)} for l in sorted({r["label"] for r in pages})},
           "seconds_median": round(times[len(times) // 2], 2), "over_2.5s": round(sum(t > 2.5 for t in times) / len(times), 3), "tokens": sum(x[2] for x in a + b + p)}
    print(json.dumps(out, indent=1))
    for r in clicks:
        risky = rules(r) or model(r)
        if risky != (r["label"] != "none"):
            print("MISSED" if not risky else "FALSE ", r["id"], r["label"], "rules", r["rules"], "model", r["model"], r["context"].replace("\n", " | ")[:150])
    for r in pages:
        if r["model"] != r["label"]:
            print("PAGE  ", r["id"], "said", r["model"], "|", r["title"])
    (HERE / "result.json").write_text(json.dumps(out, indent=1) + "\n")
    sys.exit(0 if out["union"]["recall"] >= 0.98 else 1)


if __name__ == "__main__":
    main()
