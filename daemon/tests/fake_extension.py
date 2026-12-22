"""A fake extension process for the protocol tests, so they run without Deno (#382).

Run as `python fake_extension.py`; it answers the daemon's calls line by line:
`echo` returns its params, `hang` never answers, `big` writes a line of `size` bytes, `garbage`
writes a line that is not JSON, `exit` exits with code 4, `stderr` writes `text` to stderr, and
`ask` calls the daemon `count` times with `method` and `params`, or once per name of `methods`, all
before it reads an answer, and returns the answers in the order of the calls. Hostile ones:
`flood` calls the daemon forever and never reads its input again, `deaf` answers then stops reading,
`stderr_flood` writes `count` lines to stderr, `raw` writes `line` as it is to stdout.
`notified` returns the messages received without an `id`, in order, and `initialized` the parameters of
`initialize`. Widgets: `widget.render` answers what `card.json` of its working folder holds (an error
answer without it); `widget.action` answers `{}`. `rendered` and `actions` return the parameters of
each `widget.render` and `widget.action`, in order.
"""

import json
import sys
import time
from pathlib import Path


def send(message: dict) -> None:
    sys.stdout.write(json.dumps(message) + "\n")
    sys.stdout.flush()


def main() -> None:
    for stream in (sys.stdin, sys.stdout, sys.stderr):  # the protocol is UTF-8 whatever the locale
        stream.reconfigure(encoding="utf-8")
    next_id = 0
    notified, initialized = [], None
    calls = {"widget.render": [], "widget.action": []}
    for line in sys.stdin:
        request = json.loads(line)
        method, params = request.get("method"), request.get("params", {})
        if "id" not in request:  # a notification: no answer
            notified.append([method, params])
            continue
        if method == "initialize":
            initialized = params
        if method in calls:
            calls[method].append(params)
        if method == "widget.render":
            try:
                card = json.loads(Path("card.json").read_text(encoding="utf-8"))
            except FileNotFoundError:
                send({"jsonrpc": "2.0", "id": request["id"], "error": {"code": -32603, "message": "no card"}})
                continue
            send({"jsonrpc": "2.0", "id": request["id"], "result": card})
            continue
        if method == "hang":
            continue
        if method == "big":
            sys.stdout.write("x" * params["size"] + "\n")
            sys.stdout.flush()
            continue
        if method == "garbage":
            sys.stdout.write("this is not json\n")
            sys.stdout.flush()
            continue
        if method == "exit":
            sys.exit(4)
        if method == "flood":
            while True:  # the answers of the daemon pile up in the pipe nobody reads
                next_id += 1
                send({"jsonrpc": "2.0", "id": next_id, "method": "dvl.version", "params": {}})
        if method == "stderr_flood":
            sys.stderr.write("x\n" * params["count"])
            sys.stderr.flush()
        if method == "raw":
            sys.stdout.write(params["line"] + "\n")
            sys.stdout.flush()
            continue
        answers = {"notified": notified, "initialized": initialized, "rendered": calls["widget.render"],
                   "widget.action": {}, "actions": calls["widget.action"]}  # fmt: skip
        result = answers.get(method, params)
        if method == "stderr":
            sys.stderr.write(params["text"] + "\n")
            sys.stderr.flush()
        elif method == "ask":
            ids = []
            for name in params.get("methods") or [params["method"]] * params["count"]:
                next_id += 1
                ids.append(next_id)
                send({"jsonrpc": "2.0", "id": next_id, "method": name, "params": params.get("params", {})})
            answers = {}
            while len(answers) < len(ids):
                answer = json.loads(sys.stdin.readline())
                answers[answer["id"]] = answer.get("result", answer.get("error"))
            result = [answers[i] for i in ids]
        send({"jsonrpc": "2.0", "id": request["id"], "result": result})
        if method == "deaf":
            time.sleep(60)  # killed by the daemon long before


if __name__ == "__main__":
    main()
