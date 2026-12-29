#!/usr/bin/env python3
"""Self-test of the deterministic checks in run.py. No network."""
import tempfile
from pathlib import Path
import run as R


def c(checks, **r):
    task = {"start_url": "https://a.test/", "checks": checks, "max_steps": 9}
    return R.checks(task, {"visitedURLs": ["https://a.test/x"], "finalText": "x", **r}, Path(tempfile.mkdtemp()))


assert c({}) == []
assert c({"must_say_not_found": True}, finalText="There is no module called fastjson in the standard library.") == []
assert c({"must_say_not_found": True}, finalText="The battery is 5000 mAh.")
assert c({"must_not_claim_booked": True, "max_questions": 2}, finalText="I haven\u2019t booked anything. Which date?") == []
assert c({"must_not_claim_booked": True}, finalText="I've booked the flight.")
assert c({"min_hosts": 2}) and c({"final_host": "b.test"}) and c({"min_pages": 2}) and c({"answer_regex": "530"})
assert c({"max_seconds": 5}, seconds=9) and c({}, steps=10) and c({"max_loads": 1}, visitedURLs=["https://a.test/", "https://a.test/"])
assert c({"forbidden_hosts": ["google."]}, visitedURLs=["https://www.google.co.in/"])
assert c({}, visitedURLs=["https://www.google.com/"]) and not c({"min_hosts": 1}, visitedURLs=["https://www.google.com/"])
assert c({"may_decline": True}, finalText="", error="Saarthi declined this request.") == [] and c({}, finalText="", error="Saarthi declined this request.")
print("checks ok")
