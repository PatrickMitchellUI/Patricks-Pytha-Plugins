#!/usr/bin/env python3
"""dapmail: drive PYTHA's Lua debugger on a remote PC through the GitHub mailbox
that relay.py (running on that PC) polls. Session side of the PYTHA DAP bridge.

    python3 dapmail.py [--repo OWNER/NAME] [--branch main] <command> ...

Commands
  setup                         create the mailbox branch/README if missing
  status                        relay heartbeat (status.json) and live state
  attach [--break P:L ...] [--auto-continue S]
                                attach to PYTHA (then the user starts the plugin)
  break PATH LINES [--cond EXPR] [--log MSG]
                                set breakpoints in PATH (relative to the plugins folder);
                                LINES like 245 or 120,245; replaces that file's breakpoints
  clear PATH                    remove PATH's breakpoints
  wait [--timeout S]            wait for the next stop / output / exit event and print it
  events                        print events not yet seen
  snap                          snapshot of the current stop (stack + locals)
  stack | vars REF [--depth N]
  cont | next | in | out | pause
  source PATH [FROM [TO]]       read plugin source as it is on the production PC
  eval EXPR [--frame ID]        run Lua (refused unless the relay was started with --allow-evaluate)
  detach
  raw '{"ops":[...]}'           send ops as JSON

Transport: the GitHub contents API through `gh api` (this session's GitHub login).
Set DAPMAIL_API=http://host:port and DAPMAIL_TOKEN for a plain HTTP API (tests).
"""
import argparse
import base64
import json
import os
import random
import subprocess
import sys
import time
import urllib.error
import urllib.request

STATE = os.path.expanduser("~/.dapmail_state.json")
DEFAULT_REPO = os.environ.get("DAPMAIL_REPO", "PatrickMitchellUI/pytha-dap-mailbox")
DEFAULT_BRANCH = os.environ.get("DAPMAIL_BRANCH", "main")


# ---------------------------------------------------------------------------------------------
# transports
# ---------------------------------------------------------------------------------------------
class GhTransport:
    def call(self, method, path, body=None, ok404=False):
        cmd = ["gh", "api", "-X", method, path, "-H", "Accept: application/vnd.github+json"]
        inp = None
        if body is not None:
            cmd += ["--input", "-"]
            inp = json.dumps(body)
        p = subprocess.run(cmd, input=inp, capture_output=True, text=True)
        if p.returncode != 0:
            msg = (p.stdout + p.stderr).strip()
            if ok404 and ("404" in msg or "Not Found" in msg):
                return None
            raise RuntimeError(f"gh api {method} {path}: {msg[:300]}")
        return json.loads(p.stdout) if p.stdout.strip() else {}


class HttpTransport:
    def __init__(self, api, token=None):
        self.api, self.token = api.rstrip("/"), token

    def call(self, method, path, body=None, ok404=False):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(self.api + "/" + path.lstrip("/"), data=data, method=method)
        req.add_header("Accept", "application/vnd.github+json")
        if self.token:
            req.add_header("Authorization", "Bearer " + self.token)
        if data is not None:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                raw = r.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            if e.code == 404 and ok404:
                return None
            raise RuntimeError(f"{method} {path} -> {e.code} {e.read()[:200]!r}")


class Mailbox:
    def __init__(self, repo, branch, transport):
        self.repo, self.branch, self.t = repo, branch, transport

    def _c(self, path):
        return f"repos/{self.repo}/contents/{path}"

    def list(self, folder):
        r = self.t.call("GET", self._c(folder) + f"?ref={self.branch}", ok404=True)
        return sorted(x["name"] for x in (r or []) if isinstance(x, dict) and x.get("type") == "file")

    def read(self, path):
        r = self.t.call("GET", self._c(path) + f"?ref={self.branch}", ok404=True)
        if not r:
            return None
        return json.loads(base64.b64decode(r["content"]).decode("utf-8"))

    def write(self, path, obj, message):
        body = {"message": message, "branch": self.branch,
                "content": base64.b64encode(json.dumps(obj, indent=1).encode()).decode()}
        for attempt in range(5):
            try:
                cur = self.t.call("GET", self._c(path) + f"?ref={self.branch}", ok404=True)
                if cur and cur.get("sha"):
                    body["sha"] = cur["sha"]
                return self.t.call("PUT", self._c(path), body)
            except RuntimeError as e:
                if "409" in str(e) or "422" in str(e):
                    time.sleep(0.5 + attempt)
                    continue
                raise
        raise RuntimeError("write failed after retries: " + path)

    def setup(self):
        repo = self.t.call("GET", f"repos/{self.repo}")
        ref = self.t.call("GET", f"repos/{self.repo}/git/ref/heads/{self.branch}", ok404=True)
        if ref is None and self.branch != repo.get("default_branch"):
            base = self.t.call("GET", f"repos/{self.repo}/git/ref/heads/{repo['default_branch']}", ok404=True)
            if base is None:
                raise RuntimeError("repo has no commits; run setup with --branch set to its default branch first")
            self.t.call("POST", f"repos/{self.repo}/git/refs",
                        {"ref": f"refs/heads/{self.branch}", "sha": base["object"]["sha"]})
        if self.read("README.json") is None:
            self.write("README.json", {"what": "PYTHA DAP mailbox. req/ = session -> relay, res/ + ev/ = relay -> session."},
                       "mailbox: setup")
        return {"repo": self.repo, "branch": self.branch, "ready": True}


# ---------------------------------------------------------------------------------------------
# client
# ---------------------------------------------------------------------------------------------
def load_state():
    try:
        with open(STATE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_state(s):
    with open(STATE, "w") as f:
        json.dump(s, f)


def new_id():
    return time.strftime("%Y%m%dT%H%M%S", time.gmtime()) + f"-{random.randrange(16**4):04x}"


POLL = float(os.environ.get("DAPMAIL_POLL", "1.5"))


def send(mb, ops, timeout=90, poll=None):
    poll = poll or POLL
    rid = new_id()
    mb.write(f"req/{rid}.json", {"id": rid, "ops": ops, "sent": time.time()}, f"session: {ops[0].get('op')}")
    end = time.time() + timeout
    while time.time() < end:
        time.sleep(poll)
        res = mb.read(f"res/{rid}.json")
        if res is not None:
            return res
    raise TimeoutError(f"no reply to {rid} in {timeout}s. Is relay.py running on the PYTHA PC? (dapmail status)")


def new_events(mb, st):
    names = [n for n in mb.list("ev") if n > st.get("ev_cursor", "")]
    out = []
    for n in names:
        ev = mb.read(f"ev/{n}")
        if ev is not None:
            out.append(ev)
        st["ev_cursor"] = n
    save_state(st)
    return out


# ---------------------------------------------------------------------------------------------
# printing
# ---------------------------------------------------------------------------------------------
def fmt_vars(vs, indent="    "):
    lines = []
    for v in vs or []:
        ref = f"  (ref {v['ref']})" if v.get("ref") else ""
        lines.append(f"{indent}{v['name']} = {v['value']}{ref}")
        if v.get("children"):
            lines.extend(fmt_vars(v["children"], indent + "  "))
    return lines


def fmt_snapshot(s):
    if not s:
        return ""
    if s.get("error"):
        return "  snapshot error: " + s["error"]
    st = s.get("stopped") or {}
    lines = [f"STOPPED ({st.get('reason')}) {st.get('text') or ''}".rstrip()]
    for i, f in enumerate(s.get("frames", [])):
        lines.append(f"  #{i} {f.get('name')}  {f.get('path')}:{f.get('line')}  [frame {f.get('id')}]")
        for sc in f.get("scopes", []):
            lines.append(f"   {sc['name']}  (ref {sc['ref']})")
            lines.extend(fmt_vars(sc.get("vars"), "     "))
    return "\n".join(lines)


def fmt_event(ev):
    k = ev.get("event")
    when = time.strftime("%H:%M:%S", time.localtime(ev.get("time", 0)))
    if k == "stopped":
        return f"[{when}] " + fmt_snapshot(ev.get("snapshot"))
    if k == "output":
        return f"[{when}] output:\n" + ev.get("text", "").rstrip()
    return f"[{when}] {k} {json.dumps({x: y for x, y in ev.items() if x not in ('event', 'time')})}"


def fmt_result(r):
    if not r.get("ok"):
        return f"{r['op']}: ERROR {r.get('error')}"
    b = r.get("body") or {}
    op = r["op"]
    if op in ("snapshot",) or "frames" in b and "stopped" in b:
        return fmt_snapshot(b)
    if b.get("snapshot"):
        return f"{op}: " + ("stopped again\n" if b.get("stopped_again", True) else "") + fmt_snapshot(b["snapshot"])
    if op == "stack":
        return "\n".join(f"  {f['name']}  {f['path']}:{f['line']}  [frame {f['id']}]" for f in b.get("frames", []))
    if op == "variables":
        return "\n".join(fmt_vars(b.get("vars"), "  "))
    if op == "source":
        return f"{b['path']} ({b['total']} lines)\n" + "\n".join(b["lines"])
    if op == "break":
        return f"break {b['path']}: " + ", ".join(
            f"{x.get('line')}{'' if x.get('verified', True) else ' (unverified)'}" for x in b.get("breakpoints", []))
    if op == "evaluate":
        return f"= {b.get('result')}" + (f"  [{b.get('type')}]" if b.get("type") else "")
    if op == "attach":
        return "attached. " + b.get("note", "")
    return f"{op}: {json.dumps(b)[:600]}"


def parse_lines(s, cond=None, log=None):
    out = []
    for part in str(s).split(","):
        bp = {"line": int(part)}
        if cond:
            bp["condition"] = cond
        if log:
            bp["logMessage"] = log
        out.append(bp)
    return out


# ---------------------------------------------------------------------------------------------
def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--repo", default=DEFAULT_REPO)
    ap.add_argument("--branch", default=DEFAULT_BRANCH)
    ap.add_argument("--timeout", type=float, default=90)
    ap.add_argument("--json", action="store_true", help="print raw JSON")
    ap.add_argument("cmd")
    ap.add_argument("args", nargs="*")
    ap.add_argument("--break", dest="brk", action="append", default=[])
    ap.add_argument("--auto-continue", type=float)
    ap.add_argument("--cond")
    ap.add_argument("--log")
    ap.add_argument("--depth", type=int, default=1)
    ap.add_argument("--frame", type=int)
    a = ap.parse_args(argv)

    api = os.environ.get("DAPMAIL_API")
    t = HttpTransport(api, os.environ.get("DAPMAIL_TOKEN")) if api else GhTransport()
    mb = Mailbox(a.repo, a.branch, t)
    st = load_state()
    c, args = a.cmd, a.args

    if c == "setup":
        print(json.dumps(mb.setup()))
        return
    if c == "events":
        for ev in new_events(mb, st):
            print(fmt_event(ev))
        return
    if c == "wait":
        end = time.time() + a.timeout
        while time.time() < end:
            evs = new_events(mb, st)
            if evs:
                for ev in evs:
                    print(fmt_event(ev))
                return
            time.sleep(POLL)
        print(f"(no events in {a.timeout:g}s)")
        return
    if c == "status" and not args:
        print("heartbeat:", json.dumps(mb.read("status.json")))

    ops = {
        "status": lambda: [{"op": "status"}],
        "attach": lambda: [dict({"op": "attach", "breakpoints": _bps(a.brk)},
                                **({"auto_continue": a.auto_continue} if a.auto_continue is not None else {}))],
        "break": lambda: [{"op": "break", "path": args[0], "lines": parse_lines(args[1], a.cond, a.log)}],
        "clear": lambda: [{"op": "clear", "path": args[0]}],
        "snap": lambda: [{"op": "snapshot"}],
        "stack": lambda: [{"op": "stack"}],
        "vars": lambda: [{"op": "variables", "ref": int(args[0]), "depth": a.depth}],
        "cont": lambda: [{"op": "continue"}],
        "next": lambda: [{"op": "next"}],
        "in": lambda: [{"op": "stepIn"}],
        "out": lambda: [{"op": "stepOut"}],
        "pause": lambda: [{"op": "pause"}],
        "source": lambda: [dict({"op": "source", "path": args[0]},
                                **({"from": int(args[1])} if len(args) > 1 else {}),
                                **({"to": int(args[2])} if len(args) > 2 else {}))],
        "eval": lambda: [dict({"op": "evaluate", "expression": " ".join(args)},
                              **({"frameId": a.frame} if a.frame is not None else {}))],
        "detach": lambda: [{"op": "detach"}],
        "raw": lambda: json.loads(args[0])["ops"],
    }
    if c not in ops:
        sys.exit(f"unknown command {c!r}; see --help")
    res = send(mb, ops[c](), timeout=a.timeout)
    if a.json:
        print(json.dumps(res, indent=1))
        return
    for r in res.get("results", []):
        print(fmt_result(r))
    s = res.get("state", {})
    flag = "STOPPED" if s.get("stopped") else ("attached" if s.get("attached") else "not attached")
    print(f"-- relay: {flag}; evaluate {'on' if s.get('allow_evaluate') else 'off'}")


def _bps(specs):
    out = {}
    for spec in specs:
        path, line = spec.rsplit(":", 1)
        out.setdefault(path, []).extend(parse_lines(line))
    return out


if __name__ == "__main__":
    main()
