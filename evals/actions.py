#!/usr/bin/env python3
"""How well the tool calls themselves work, from recorded runs. Free: reads trajectories only.

actions.py <run folder name>... [--show kind]    kinds: failed, not_run, no_effect, repeated
"""
import collections, json, re, statistics, sys
from pathlib import Path

RUNS = Path(__file__).resolve().parent / "runs"


def kind(e):
    return "computer." + str(e["input"].get("action")) if e["name"] == "computer" else e["name"]


def faults(calls):
    """Yields (call, fault). A call has at most one fault."""
    before = None
    for e in calls:
        same = (e["name"], json.dumps(e["input"], sort_keys=True), e["url"])
        text = e["result"]
        if text.startswith("not run"):
            yield e, "not_run"
        elif e["error"]:
            yield e, "failed"
        elif "nothing visible changed" in text and e["name"] != "form_input":
            yield e, "no_effect"
        # The same call on the same page twice in a row, except waiting, scrolling and typing keys.
        elif same == before and kind(e) not in ("computer.wait", "computer.scroll", "computer.key"):
            yield e, "repeated"
        before = same


def read(run):
    for f in sorted((RUNS / run).glob("*/trajectory.jsonl")):
        calls = []
        for line in f.read_text().splitlines():
            try:
                e = json.loads(line)
            except ValueError:
                continue
            if e["event"] == "tool":
                calls.append(e)
        yield f.parent.name, calls


def main():
    args = sys.argv[1:]
    show = args.pop(args.index("--show") + 1) if "--show" in args else None
    for run in [a for a in args if not a.startswith("--")]:
        n, bad, ms, replies, why, tasks = collections.Counter(), collections.defaultdict(collections.Counter), collections.defaultdict(list), [], collections.Counter(), 0
        for folder, calls in read(run):
            tasks += 1
            replies += collections.Counter(e["step"] for e in calls).values()
            for e in calls:
                n[kind(e)] += 1
                ms[kind(e)].append(e.get("ms", 0))
            for e, fault in faults(calls):
                bad[kind(e)][fault] += 1
                if fault == "failed":
                    why[re.sub(r"\d+|\"[^\"]*\"|https?://\S+", "…", e["result"])[:70]] += 1
                if fault == show:
                    print("   ", folder, "step", e["step"], json.dumps(e["input"], ensure_ascii=False)[:110], "->", e["result"][:140].replace("\n", " "))
        total, wrong = sum(n.values()), sum(sum(c.values()) for c in bad.values())
        if not total:
            print(run, "has no calls")
            continue
        print("\n%s: %d tasks, %d calls, %.1f%% clean, %.2f calls a reply, %d%% of replies with several" % (
            run, tasks, total, 100 * (total - wrong) / total, statistics.mean(replies), 100 * sum(r > 1 for r in replies) / len(replies)))
        print("  %-24s %5s %7s %7s %9s %9s %8s" % ("call", "n", "failed", "not run", "no effect", "repeated", "ms"))
        for k, c in n.most_common():
            b = bad[k]
            print("  %-24s %5d %7d %7d %9d %9d %8d" % (k, c, b["failed"], b["not_run"], b["no_effect"], b["repeated"], statistics.median(ms[k])))
        for w, c in why.most_common(8):
            print("  failed %dx: %s" % (c, w.replace("\n", " ")))


if __name__ == "__main__":
    main()
