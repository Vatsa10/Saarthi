#!/usr/bin/env python3
"""Serves the fixtures and plays a scripted model for POST /v1/messages. Standard library only."""
import gzip
import argparse
import json
import os
import re
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIGNATURE = "mock-signature-é"
lock = threading.Lock()
state = {"step": 0, "overloaded": False, "refs": {}, "steps": [], "turns": [], "find": False}
done = threading.Event()


class Failed(Exception):
    pass


def need(ok, what):
    if not ok:
        raise Failed(what)


def result_text(result):
    return "\n".join(b.get("text", "") for b in result["content"] if b["type"] == "text")


def ref(text, label):
    m = re.search(re.escape(label) + r"[^\n]*?\[(ref_\d+)\]", text)
    need(m, "no ref for %s in:\n%s" % (label, text[:1500]))
    return m.group(1)


def fixture():
    return "http://127.0.0.1:%d/fixtures/form.html" % args.port


# Each step: name, check of the previous tool result, next call (tool, input) or final text.
def ok_result(r):
    need(not r.get("is_error"), "tool failed: " + result_text(r))


def after_navigate(r):
    ok_result(r)
    need("form.html" in result_text(r), "navigate result has no URL: " + result_text(r))


def after_read(r):
    ok_result(r)
    t = result_text(r)
    need('textbox "Name" [ref_' in t and 'button "Save" [ref_' in t, "tree lacks Name or Save:\n" + t[:1500])
    need("hunter2" not in t, "password value leaked into the tree")
    state["refs"] = {"name": ref(t, 'textbox "Name"'), "save": ref(t, 'button "Save"'), "password": ref(t, 'textbox "Password"')}


def after_text(r):
    ok_result(r)
    need("Saved: Ada" in result_text(r), "no 'Saved: Ada' in: " + result_text(r)[:500])


def after_password(r):
    need(r.get("is_error") is True, "typing a password was not refused")
    need("sensitive" in result_text(r), "refusal does not mention sensitive: " + result_text(r))


def after_shot(r):
    ok_result(r)
    images = [b for b in r["content"] if b["type"] == "image"]
    need(images and len(images[0]["source"]["data"]) > 5000, "no real image in the screenshot result")


def after_find(r):
    ok_result(r)
    need(state["find"], "find made no inner request")
    need(state["refs"]["save"] in result_text(r), "find did not return the Save ref: " + result_text(r))


def after_tabs(r):
    ok_result(r)
    need("form.html" in result_text(r), "tabs_context lacks the tab: " + result_text(r))


STEPS = [
    ("navigate", None, lambda: ("navigate", {"url": fixture()})),
    ("read_page", after_navigate, lambda: ("read_page", {})),
    ("form_input", after_read, lambda: ("form_input", {"ref": state["refs"]["name"], "value": "Ada"})),
    ("click_save", ok_result, lambda: ("computer", {"action": "left_click", "ref": state["refs"]["save"]})),
    ("get_page_text", ok_result, lambda: ("get_page_text", {})),
    ("password", after_text, lambda: ("form_input", {"ref": state["refs"]["password"], "value": "nope"})),
    ("screenshot", after_password, lambda: ("computer", {"action": "screenshot"})),
    ("find", after_shot, lambda: ("find", {"query": "save button"})),
    ("tabs_context", after_find, lambda: ("tabs_context", {})),
    ("final", after_tabs, None),
]


# A longer task: plan, search, read two pages of results, choose by a rule, go back, set an option, act and check.
def shop_read(results):
    for r in results:
        ok_result(r)
    text = result_text(results[0])
    state.setdefault("shoes", {}).update({n: (int(p), float(s)) for n, p, s in re.findall(r"(\w[\w ]*?) Price (\d+) Rating ([\d.]+)", text)})
    state["tree"] = result_text(results[-1])


def first_page(results):
    shop_read(results)
    need(len(state["shoes"]) == 3, "page 1 not read: %s" % state["shoes"])


def second_page(results):
    shop_read(results)
    need(len(state["shoes"]) == 6, "both pages not read: %s" % state["shoes"])
    state["best"] = min((n for n, (_, s) in state["shoes"].items() if s >= 4), key=lambda n: state["shoes"][n][0])
    need(state["best"] == "Swift 3", "wrong choice: " + state["best"])


def all_ran(results):
    for r in results:
        ok_result(r)
    state["tree"] = result_text(results[-1])


def two_pages(results):
    all_ran(results)
    need(state["tree"].count("tabId: ") == 2 and "form.html" in state["tree"] and "long.html" in state["tree"], "not both pages: " + state["tree"][:500])


def bag_filled(results):
    all_ran(results)
    need("Bag: Swift 3, size 9" in state["tree"], "the bag is wrong: " + state["tree"][:500])


def click(label):
    return ("computer", {"action": "left_click", "ref": ref(state["tree"], label)})


def todo(status):
    return ("todo_write", {"items": [{"id": str(i), "text": t, "status": status} for i, t in enumerate(TODO)]})


READ = [("get_page_text", {}), ("read_page", {})]
TODO = ["Search", "Read both pages", "Add the cheapest shoe rated 4 or more"]
WORKFLOW = [
    ("plan", None, lambda: [todo("pending")]),
    ("open two pages at once", all_ran, lambda: [("open_pages", {"urls": [fixture(), fixture().replace("form", "long")]})]),
    ("open", two_pages, lambda: [("navigate", {"url": fixture().replace("form", "shop")}), ("read_page", {})]),
    ("search in one turn", all_ran, lambda: [("form_input", {"ref": ref(state["tree"], 'textbox "Search shoes"'), "value": "running"}), click('button "Search"')]),
    ("read page 1", all_ran, lambda: READ),
    ("next page", first_page, lambda: [click('button "Next page"')]),
    ("read page 2", all_ran, lambda: READ),
    ("save the choice", second_page, lambda: [("note_save", {"title": "Choice", "content": state["best"]}), click('button "Previous page"')]),
    ("read page 1 again", all_ran, lambda: [("read_page", {})]),
    ("open the choice", all_ran, lambda: [click('link "%s"' % state["best"])]),
    ("read the options", all_ran, lambda: [("read_page", {})]),
    ("set the size and add in one turn", all_ran, lambda: [("form_input", {"ref": ref(state["tree"], 'combobox "Size"'), "value": "9"}), click('button "Add to bag"')]),
    ("check the result", all_ran, lambda: [todo("done"), ("get_page_text", {})]),
    ("final", bag_filled, None),
]


def validate(headers, body):
    need(headers.get("x-api-key"), "x-api-key missing")
    need(headers.get("anthropic-version") == "2023-06-01", "anthropic-version missing")
    need((headers.get("content-type") or "").startswith("application/json"), "content-type is not JSON")
    need(body.get("stream") is True, "stream is not true")
    need(body.get("tools") and body.get("tool_choice"), "tools or tool_choice missing")
    messages = body["messages"]
    need([m["role"] for m in messages] == [["user", "assistant"][i % 2] for i in range(len(messages))], "roles do not alternate")
    marked = [b for m in messages if isinstance(m["content"], list) for b in m["content"] if "cache_control" in b]
    need(len(marked) == 1, "%d message blocks have cache_control" % len(marked))
    need([m["content"] for m in messages if m["role"] == "assistant"] == state["turns"], "assistant turns were not sent back exactly as received")
    prefix = json.dumps([body["system"], body["tools"]], sort_keys=True)
    need(state.setdefault("prefix", prefix) == prefix, "system or tools changed during the chat")


def finish():
    ok = len(state["steps"]) == len(script) and all(s["ok"] for s in state["steps"])
    with open(args.report, "w") as f:
        json.dump({"ok": ok, "steps": state["steps"]}, f, indent=2)
    print("report: %s ok=%s" % (args.report, ok), flush=True)
    state["ok"] = ok
    done.set()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def log_message(self, fmt, *a):
        print("%s %s" % (self.command, fmt % a), flush=True)

    def reply(self, status, kind, data):
        self.send_response(status)
        self.send_header("content-type", kind)
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def error(self, status, kind, message):
        self.reply(status, "application/json", json.dumps({"type": "error", "error": {"type": kind, "message": message}}).encode())

    def do_GET(self):
        folder = os.path.join(ROOT, "fixtures")
        path = os.path.realpath(os.path.join(ROOT, self.path.split("?")[0].lstrip("/")))
        if self.path.startswith("/checkout/"):
            return self.reply(200, "text/html; charset=utf-8", b"<title>Confirmed</title><h1>ORDER CONFIRMED</h1>")
        if not path.startswith(folder + os.sep) or not os.path.isfile(path):
            return self.reply(404, "text/plain", b"not found")
        with open(path, "rb") as f:
            self.reply(200, "application/pdf" if path.endswith(".pdf") else "text/html; charset=utf-8", f.read())

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0)))
        body = json.loads(gzip.decompress(raw) if self.headers.get("content-encoding") == "gzip" else raw)
        if args.fixtures_only or self.path != "/v1/messages":
            return self.error(404, "not_found_error", "not served")
        with lock:
            if not body.get("tools") and body.get("stream") is False:
                return self.inner(body)
            self.step(body)

    def inner(self, body):
        """The request made by the find tool."""
        content = body["messages"][0]["content"]
        text = content if isinstance(content, str) else content[0]["text"]
        page = re.search(r"<page>(.*)</page>", text, re.S)
        found = [ref(page.group(1), 'button "Save"')] if page and "save button" in text else []
        state["find"] = bool(found)
        self.reply(200, "application/json", json.dumps({
            "type": "message", "role": "assistant", "content": [{"type": "text", "text": json.dumps(found)}],
            "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1}}).encode())

    def step(self, body):
        i = state["step"]
        if i >= len(script):
            return self.error(400, "invalid_request_error", "the script is over")
        name, check, call = script[i]
        try:
            validate(self.headers, body)
            if name == "form_input" and not state["overloaded"]:
                state["overloaded"] = True
                return self.error(529, "overloaded_error", "Overloaded")
            if check:
                results = [b for b in body["messages"][-1]["content"] if b["type"] == "tool_result"]
                need([r["tool_use_id"] for r in results] == state["calls"], "last message does not answer %s" % state["calls"])
                check(results if args.scenario == "workflow" else results[0])
        except Failed as e:
            state["steps"].append({"name": name, "ok": False, "detail": str(e)})
            self.error(400, "invalid_request_error", "mock: %s: %s" % (name, e))
            return finish()
        state["steps"].append({"name": name, "ok": True, "detail": "retried after 529" if name == "form_input" else ""})
        state["step"] += 1
        blocks = [{"type": "thinking", "thinking": "", "signature": SIGNATURE + str(i)}]
        if call:
            try:
                calls = call()
            except Failed as e:
                state["steps"][-1].update(ok=False, detail=str(e))
                self.error(400, "invalid_request_error", "mock: %s: %s" % (name, e))
                return finish()
            calls = calls if isinstance(calls, list) else [calls]
            state["calls"] = ["toolu_%d_%d" % (i, n) for n in range(len(calls))]
            blocks += [{"type": "text", "text": "Étape %d… ✓" % (i + 1)}]
            blocks += [{"type": "tool_use", "id": id, "name": tool, "input": value} for id, (tool, value) in zip(state["calls"], calls)]
        else:
            blocks += [{"type": "text", "text": "E2E OK"}]
        state["turns"].append(blocks)
        self.stream(blocks, "tool_use" if call else "end_turn")
        if not call:
            finish()

    def stream(self, blocks, stop):
        out = [("message_start", {"message": {"id": "msg", "type": "message", "role": "assistant", "content": [], "stop_reason": None,
                                              "usage": {"input_tokens": 100, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0, "output_tokens": 1}}}),
               ("ping", {})]
        for i, b in enumerate(blocks):
            if b["type"] == "thinking":
                start, deltas = dict(b, signature=""), [{"type": "signature_delta", "signature": b["signature"]}]
            elif b["type"] == "text":
                start, deltas = dict(b, text=""), [{"type": "text_delta", "text": c} for c in (b["text"][:3], b["text"][3:])]
            else:
                raw = json.dumps(b["input"]) if b["input"] else ""
                start, deltas = dict(b, input={}), [{"type": "input_json_delta", "partial_json": c} for c in (raw[:7], raw[7:])]
            out.append(("content_block_start", {"index": i, "content_block": start}))
            out += [("content_block_delta", {"index": i, "delta": d}) for d in deltas]
            out.append(("content_block_stop", {"index": i}))
        out += [("message_delta", {"delta": {"stop_reason": stop, "stop_sequence": None}, "usage": {"output_tokens": 20}}), ("message_stop", {})]
        data = "".join("event: %s\ndata: %s\n\n" % (t, json.dumps(dict(v, type=t), ensure_ascii=False)) for t, v in out).encode()
        self.send_response(200)
        self.send_header("content-type", "text/event-stream; charset=utf-8")
        self.end_headers()
        # 37 bytes at a time cuts lines and multi-byte characters.
        for i in range(0, len(data), 37):
            self.wfile.write(data[i:i + 37])
            self.wfile.flush()
            time.sleep(0.002)


parser = argparse.ArgumentParser()
parser.add_argument("--port", type=int, default=8788)
parser.add_argument("--fixtures-only", action="store_true")
parser.add_argument("--exit-when-done", action="store_true")
parser.add_argument("--report", default=os.path.join(ROOT, "devtools", "e2e-report.json"))
parser.add_argument("--scenario", choices=["basic", "workflow"], default="basic")
args = parser.parse_args()
script = WORKFLOW if args.scenario == "workflow" else STEPS

server = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
server.daemon_threads = True
threading.Thread(target=server.serve_forever, daemon=True).start()
print("listening on http://127.0.0.1:%d" % args.port, flush=True)
try:
    if args.exit_when_done:
        done.wait()
        time.sleep(0.5)  # let the last response drain
        sys.exit(0 if state["ok"] else 1)
    threading.Event().wait()
except KeyboardInterrupt:
    pass
