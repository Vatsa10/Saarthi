#!/usr/bin/env python3
"""Records real Messages API streams into fixtures/streams for the parser tests. Reads ANTHROPIC_API_KEY from the environment."""
import json, os, urllib.request
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "fixtures/streams"
FORM = {"name": "form_input", "description": "Sets a field.", "input_schema": {"type": "object", "properties": {"ref": {"type": "string"}, "value": {"type": "string"}}, "required": ["ref", "value"]}}
CHOICE = {"name": "choose", "description": "Gives the answer.", "input_schema": {"type": "object", "properties": {"choice": {"type": "string", "enum": ["purchase", "none"]}}, "required": ["choice"]}}
CASES = {
    "parallel-tools": {"model": "claude-sonnet-5-6", "max_tokens": 2000, "output_config": {"effort": "high"}, "tools": [FORM], "messages": [{"role": "user", "content":
        "A form has the fields ref_1 (total price in rupees), ref_2 (seats) and ref_3 (city). Seats are numbered 17 to 43, every third one is taken starting at 17, "
        "and each free seat costs 137 rupees. Work out how many seats are free and the total price, then fill in all three fields in one reply. The city is नई दिल्ली."}]},
    "answer": {"model": "claude-haiku-5-5", "max_tokens": 200, "thinking": {"type": "disabled"}, "messages": [{"role": "user", "content": "Say hello in Hindi, with one emoji."}]},
    "cut-off": {"model": "claude-haiku-5-5", "max_tokens": 20, "thinking": {"type": "disabled"}, "messages": [{"role": "user", "content": "Write a long story."}]},
    "forced-choice": {"model": "claude-haiku-5-5", "max_tokens": 64, "thinking": {"type": "disabled"}, "tools": [CHOICE], "tool_choice": {"type": "tool", "name": "choose"},
                      "messages": [{"role": "user", "content": "What does a button named \"Pay now\" do?"}]},
}
OUT.mkdir(parents=True, exist_ok=True)
for name, body in CASES.items():
    req = urllib.request.Request("https://api.anthropic.com/v1/messages", json.dumps(dict(body, stream=True)).encode(), {
        "content-type": "application/json", "x-api-key": os.environ["ANTHROPIC_API_KEY"], "anthropic-version": "2023-06-01"})
    data = urllib.request.urlopen(req, timeout=120).read()
    (OUT / (name + ".sse")).write_bytes(data)
    print(name, len(data))
