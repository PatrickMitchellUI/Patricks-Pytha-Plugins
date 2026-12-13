"""PYTHA DAP relay: lets a remote Claude session debug Lua plugins on this PC
through a GitHub "mailbox", without installing Claude (or anything) here.

    PYTHA (V26 Lua debug server, 127.0.0.1:4711)  <-- DAP -->  relay.py  <-- GitHub API -->  mailbox repo  <-->  Claude session

Only the Python standard library is used. Nothing listens on the network: the
relay connects out to PYTHA on localhost and out to api.github.com, and polls.

Run it yourself, in a console you can see, and stop it with Ctrl+C:

    python relay.py set-token            (once: stores a GitHub token, encrypted for this Windows user)
    python relay.py run --repo PatrickMitchellUI/pytha-dap-mailbox

Safety (production PC):
  * Read-mostly by default. Breakpoints, logpoints, stack, variables, stepping and
    reading plugin source are allowed. Running Lua (`evaluate`, `setVariable`)
    is refused unless you start the relay with --allow-evaluate.
  * Never leaves PYTHA frozen: if execution is stopped and no request arrives for
    --auto-continue seconds (default 45), the relay continues by itself.
  * Every request is printed in this window before it runs.
  * Source reads are limited to .lua/.xml/.txt files inside the plugins folder.
  * Ctrl+C resumes PYTHA if stopped, detaches and exits.

Mailbox layout (one branch of one repo):
  req/<id>.json     written by the session: {"id", "ops": [{"op": ..., ...}, ...]}
  res/<id>.json     written here: {"id", "results": [...], "state": {...}}
  ev/<stamp>.json   written here: stops (with a snapshot), logpoint output, auto-continue, exit
  status.json       written here: relay heartbeat and state
"""
import argparse
import base64
import ctypes
import itertools
import json
import os
import queue
import socket
import sys
import threading
import time
import urllib.error
import urllib.request

VERSION = "0.1"
SAFE_OPS = {"attach", "detach", "break", "clear", "continue", "next", "stepIn", "stepOut", "pause",
            "stack", "scopes", "variables", "snapshot", "source", "status", "config"}
EVAL_OPS = {"evaluate", "setVariable"}
SOURCE_EXT = (".lua", ".xml", ".txt", ".xlf")


# --------------------------------------------------------------------------------------------
# token storage: DPAPI (Windows, bound to this user) or env var PYTHA_RELAY_TOKEN
# --------------------------------------------------------------------------------------------
class _Blob(ctypes.Structure):
    _fields_ = [("cbData", ctypes.c_ulong), ("pbData", ctypes.POINTER(ctypes.c_char))]


def _dpapi(data, protect):
    crypt32 = ctypes.windll.crypt32
    kernel32 = ctypes.windll.kernel32
    buf = ctypes.create_string_buffer(data, len(data))
    blob_in = _Blob(len(data), buf)
    blob_out = _Blob()
    fn = crypt32.CryptProtectData if protect else crypt32.CryptUnprotectData
    if not fn(ctypes.byref(blob_in), None, None, None, None, 0, ctypes.byref(blob_out)):
        raise OSError("DPAPI call failed")
    try:
        return ctypes.string_at(blob_out.pbData, blob_out.cbData)
    finally:
        kernel32.LocalFree(blob_out.pbData)


def default_token_file():
    base = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
    return os.path.join(base, "PythaDapRelay", "token.bin")


def save_token(token, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = token.encode("utf-8")
    if os.name == "nt":
        data = _dpapi(data, True)
    with open(path, "wb") as f:
        f.write(data)


def load_token(path):
    if os.environ.get("PYTHA_RELAY_TOKEN"):
        return os.environ["PYTHA_RELAY_TOKEN"]
    with open(path, "rb") as f:
        data = f.read()
    if os.name == "nt":
        data = _dpapi(data, False)
    return data.decode("utf-8").strip()


# --------------------------------------------------------------------------------------------
# GitHub contents-API mailbox
# --------------------------------------------------------------------------------------------
class Mailbox:
    def __init__(self, repo, branch, token, api="https://api.github.com"):
        self.base = f"{api.rstrip('/')}/repos/{repo}"
        self.branch = branch
        self.token = token

    def _call(self, method, url, body=None, ok404=False):
        data = json.dumps(body).encode("utf-8") if body is not None else None
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Accept", "application/vnd.github+json")
        req.add_header("X-GitHub-Api-Version", "2022-11-28")
        req.add_header("User-Agent", "pytha-dap-relay/" + VERSION)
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
            raise RuntimeError(f"GitHub {method} {url.split('/repos/')[-1]} -> {e.code} {e.read()[:200]!r}")

    def _url(self, path):
        return f"{self.base}/contents/{path}"

    def list(self, folder):
        r = self._call("GET", self._url(folder) + f"?ref={self.branch}", ok404=True)
        return sorted(x["name"] for x in (r or []) if isinstance(x, dict) and x.get("type") == "file")

    def read(self, path):
        r = self._call("GET", self._url(path) + f"?ref={self.branch}", ok404=True)
        if not r:
            return None, None
        return json.loads(base64.b64decode(r["content"]).decode("utf-8")), r.get("sha")

    def write(self, path, obj, message=None):
        body = {"message": message or f"relay: {path}", "branch": self.branch,
                "content": base64.b64encode(json.dumps(obj, indent=1).encode("utf-8")).decode("ascii")}
        for attempt in range(5):
            try:
                _, sha = self.read(path)
                if sha:
                    body["sha"] = sha
                return self._call("PUT", self._url(path), body)
            except RuntimeError as e:
                if "409" in str(e) or "422" in str(e):   # branch moved under us; retry
                    time.sleep(0.5 + attempt)
                    continue
                raise
        raise RuntimeError(f"could not write {path} after retries")


# --------------------------------------------------------------------------------------------
# DAP client for PYTHA's embedded debug server (same framing as tools/pytha_dap.py)
# --------------------------------------------------------------------------------------------
class Dap:
    def __init__(self, host, port, timeout=10.0):
        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.settimeout(None)
        self.timeout = timeout
        self.seq = itertools.count(1)
        self.pending = {}
        self.events = queue.Queue()
        self.alive = True
        threading.Thread(target=self._reader, daemon=True).start()

    def _send(self, msg):
        body = json.dumps(msg).encode("utf-8")
        self.sock.sendall(b"Content-Length: %d\r\n\r\n" % len(body) + body)

    def _reader(self):
        buf = b""
        while True:
            try:
                chunk = self.sock.recv(65536)
            except OSError:
                chunk = b""
            if not chunk:
                self.alive = False
                self.events.put({"type": "event", "event": "_disconnected"})
                return
            buf += chunk
            while b"\r\n\r\n" in buf:
                head, rest = buf.split(b"\r\n\r\n", 1)
                length = next(int(h.split(b":")[1]) for h in head.split(b"\r\n")
                              if h.lower().startswith(b"content-length"))
                if len(rest) < length:
                    break
                msg, buf = json.loads(rest[:length]), rest[length:]
                if msg.get("type") == "response":
                    q = self.pending.pop(msg.get("request_seq"), None)
                    if q:
                        q.put(msg)
                elif msg.get("type") == "event":
                    self.events.put(msg)

    def request(self, command, arguments=None, timeout=None):
        seq = next(self.seq)
        q = queue.Queue()
        self.pending[seq] = q
        self._send({"seq": seq, "type": "request", "command": command, "arguments": arguments or {}})
        resp = q.get(timeout=timeout or self.timeout)
        if not resp.get("success", False):
            raise RuntimeError(f"{command}: {resp.get('message')} {json.dumps(resp.get('body', ''))[:200]}")
        return resp.get("body", {}) or {}

    def close(self):
        try:
            self.request("disconnect", {"terminateDebuggee": False}, timeout=2)
        except Exception:
            pass
        try:
            self.sock.close()
        except OSError:
            pass


# --------------------------------------------------------------------------------------------
# the relay
# --------------------------------------------------------------------------------------------
def now_stamp():
    return time.strftime("%Y%m%dT%H%M%S") + f"{int(time.time() * 1000) % 1000:03d}"


def clip(v, n=300):
    s = v if isinstance(v, str) else json.dumps(v)
    return s if len(s) <= n else s[:n] + "..."


class Relay:
    def __init__(self, args, mailbox, log=print):
        self.a = args
        self.mb = mailbox
        self.log = log
        self.dap = None
        self.stopped = None              # {"threadId", "reason", "text", "since"}
        self.last_request = time.time()
        self.done = set()
        self.ev_n = itertools.count(1)
        self.output = []
        self.output_since = None
        self.snap_cfg = {"frames": 3, "vars_frames": 1, "depth": 1, "max_children": 40}
        self.auto_continue = args.auto_continue
        self.plugins = os.path.abspath(os.path.expandvars(args.plugins))
        self.last_status = 0

    # ---- paths --------------------------------------------------------------------------------
    def full_path(self, p):
        p = p.replace("/", os.sep)
        return p if os.path.isabs(p) else os.path.join(self.plugins, p)

    def short_path(self, p):
        if not p:
            return p
        try:
            rel = os.path.relpath(p, self.plugins)
            return p if rel.startswith("..") else rel.replace(os.sep, "/")
        except ValueError:
            return p

    # ---- DAP helpers --------------------------------------------------------------------------
    def need_dap(self):
        if not self.dap or not self.dap.alive:
            raise RuntimeError("not attached (send op 'attach' first; is 'Enable Lua Debugger' on in PYTHA?)")
        return self.dap

    def frames(self, levels):
        tid = (self.stopped or {}).get("threadId", 1)
        fr = self.need_dap().request("stackTrace", {"threadId": tid, "levels": levels}).get("stackFrames", [])
        return [{"id": f.get("id"), "name": f.get("name"), "path": self.short_path((f.get("source") or {}).get("path")),
                 "line": f.get("line")} for f in fr]

    def variables(self, ref, depth, max_children):
        out = []
        for v in self.need_dap().request("variables", {"variablesReference": ref}).get("variables", [])[:max_children]:
            item = {"name": v.get("name"), "value": clip(v.get("value", "")), "type": v.get("type")}
            if v.get("variablesReference"):
                item["ref"] = v["variablesReference"]
                if depth > 1:
                    item["children"] = self.variables(v["variablesReference"], depth - 1, max_children)
            out.append(item)
        return out

    def snapshot(self, cfg=None):
        c = dict(self.snap_cfg, **(cfg or {}))
        frames = self.frames(c["frames"])
        for f in frames[: c["vars_frames"]]:
            f["scopes"] = []
            for s in self.need_dap().request("scopes", {"frameId": f["id"]}).get("scopes", []):
                f["scopes"].append({"name": s.get("name"), "ref": s.get("variablesReference"),
                                    "vars": self.variables(s.get("variablesReference"), c["depth"], c["max_children"])})
        return {"stopped": self.stopped, "frames": frames}

    def wait_for_stop(self, seconds):
        end = time.time() + seconds
        while time.time() < end:
            self.pump_events(block=0.1)
            if self.stopped:
                return True
        return False

    # ---- ops ----------------------------------------------------------------------------------
    def op_attach(self, o):
        if self.dap and self.dap.alive:
            self.dap.close()
        self.dap = Dap(self.a.host, self.a.port)
        caps = self.dap.request("initialize", {"clientID": "pytha-dap-relay", "adapterID": "pytha-lua",
                                               "pathFormat": "path", "linesStartAt1": True,
                                               "columnsStartAt1": True, "supportsVariableType": True})
        self.dap.request("attach", {"request": "attach", "type": "pytha-lua"})
        for path, lines in (o.get("breakpoints") or {}).items():
            self.op_break({"path": path, "lines": lines})
        self.dap.request("configurationDone")
        self.op_config(o)
        return {"capabilities": caps, "plugins": self.plugins,
                "note": "Attached. Start the plugin in PYTHA now (only plugins started after attaching can be debugged)."}

    def op_detach(self, o):
        if self.stopped:
            self.op_continue({})
        if self.dap:
            self.dap.close()
        self.dap = None
        self.stopped = None
        return {"detached": True}

    def op_config(self, o):
        if "auto_continue" in o:
            self.auto_continue = float(o["auto_continue"])
        if isinstance(o.get("snapshot"), dict):
            self.snap_cfg.update({k: int(v) for k, v in o["snapshot"].items() if k in self.snap_cfg})
        return {"auto_continue": self.auto_continue, "snapshot_cfg": self.snap_cfg}

    def op_break(self, o):
        lines = []
        for b in o.get("lines", []):
            lines.append(b if isinstance(b, dict) else {"line": int(b)})
        body = self.need_dap().request("setBreakpoints", {"source": {"path": self.full_path(o["path"])},
                                                          "breakpoints": lines})
        return {"path": o["path"], "breakpoints": body.get("breakpoints", [])}

    def op_clear(self, o):
        return self.op_break({"path": o["path"], "lines": []})

    def _resume(self, command, o):
        tid = (self.stopped or {}).get("threadId", 1)
        self.need_dap().request(command, {"threadId": tid})
        self.stopped = None
        wait = float(o.get("wait", 3))
        if wait > 0 and self.wait_for_stop(wait):
            return {"resumed": command, "stopped_again": True, "snapshot": self.snapshot()}
        return {"resumed": command, "stopped_again": False}

    def op_continue(self, o):
        return self._resume("continue", o)

    def op_next(self, o):
        return self._resume("next", o)

    def op_stepIn(self, o):
        return self._resume("stepIn", o)

    def op_stepOut(self, o):
        return self._resume("stepOut", o)

    def op_pause(self, o):
        threads = self.need_dap().request("threads").get("threads", [])
        tid = threads[0]["id"] if threads else 1
        self.dap.request("pause", {"threadId": tid})
        if self.wait_for_stop(float(o.get("wait", 5))):
            return {"snapshot": self.snapshot()}
        return {"paused": False, "note": "no stop event (is a plugin running?)"}

    def op_stack(self, o):
        return {"frames": self.frames(int(o.get("levels", 20)))}

    def op_scopes(self, o):
        return {"scopes": self.need_dap().request("scopes", {"frameId": int(o["frameId"])}).get("scopes", [])}

    def op_variables(self, o):
        return {"vars": self.variables(int(o["ref"]), int(o.get("depth", 1)), int(o.get("max_children", 100)))}

    def op_snapshot(self, o):
        if not self.stopped:
            raise RuntimeError("not stopped")
        return self.snapshot(o.get("cfg"))

    def op_evaluate(self, o):
        args = {"expression": o["expression"], "context": o.get("context", "repl")}
        if o.get("frameId") is not None:
            args["frameId"] = int(o["frameId"])
        elif self.stopped:
            fr = self.frames(1)
            if fr:
                args["frameId"] = fr[0]["id"]
        return self.need_dap().request("evaluate", args)

    def op_setVariable(self, o):
        return self.need_dap().request("setVariable", {"variablesReference": int(o["ref"]),
                                                       "name": o["name"], "value": str(o["value"])})

    def op_source(self, o):
        full = os.path.abspath(self.full_path(o["path"]))
        root = os.path.abspath(self.plugins)
        if os.path.commonpath([full, root]) != root or not full.lower().endswith(SOURCE_EXT):
            raise RuntimeError("source: only .lua/.xml/.txt/.xlf files inside the plugins folder")
        with open(full, "r", encoding="utf-8", errors="replace") as f:
            lines = f.read().splitlines()
        a = max(1, int(o.get("from", 1)))
        b = min(len(lines), int(o.get("to", len(lines))))
        return {"path": o["path"], "total": len(lines), "from": a,
                "lines": [f"{i}: {lines[i - 1]}" for i in range(a, b + 1)]}

    def op_status(self, o):
        return self.state()

    # ---- loop ---------------------------------------------------------------------------------
    def state(self):
        return {"relay": VERSION, "attached": bool(self.dap and self.dap.alive), "stopped": self.stopped,
                "allow_evaluate": self.a.allow_evaluate, "auto_continue": self.auto_continue,
                "plugins": self.plugins, "time": time.strftime("%Y-%m-%d %H:%M:%S")}

    def event(self, kind, body):
        name = f"ev/{now_stamp()}-{next(self.ev_n):04d}.json"
        self.mb.write(name, {"event": kind, "time": time.time(), **body}, f"relay: {kind}")
        self.log(f"  -> event {kind}")

    def pump_events(self, block=0.0):
        if not self.dap:
            return
        try:
            ev = self.dap.events.get(timeout=block) if block else self.dap.events.get_nowait()
        except queue.Empty:
            return
        while True:
            e, body = ev.get("event"), ev.get("body", {}) or {}
            if e == "stopped":
                self.stopped = {"threadId": body.get("threadId", 1), "reason": body.get("reason"),
                                "text": body.get("text") or body.get("description"), "since": time.time()}
                self.last_request = time.time()
                self.log(f"  PYTHA stopped: {self.stopped['reason']} {self.stopped['text'] or ''}")
                try:
                    snap = self.snapshot()
                except Exception as ex:
                    snap = {"error": str(ex)}
                self.event("stopped", {"snapshot": snap})
            elif e == "continued":
                self.stopped = None
            elif e == "output":
                self.output.append(body.get("output", ""))
                self.output_since = self.output_since or time.time()
            elif e in ("terminated", "exited", "_disconnected"):
                self.stopped = None
                self.event(e.lstrip("_"), {"body": body})
                if e == "_disconnected":
                    self.dap = None
            try:
                ev = self.dap.events.get_nowait() if self.dap else None
            except queue.Empty:
                ev = None
            if ev is None:
                break

    def flush_output(self):
        if self.output and time.time() - (self.output_since or 0) >= 2:
            text, self.output, self.output_since = "".join(self.output), [], None
            self.event("output", {"text": text[-20000:]})

    def handle_request(self, name):
        req, _ = self.mb.read(f"req/{name}")
        if req is None:
            return
        rid = req.get("id") or name[:-5]
        results = []
        for o in req.get("ops", []):
            op = o.get("op")
            self.log(f"[{rid}] {op} {clip({k: v for k, v in o.items() if k != 'op'}, 160)}")
            try:
                if op in EVAL_OPS and not self.a.allow_evaluate:
                    raise PermissionError(f"'{op}' runs Lua in PYTHA and is off. Restart the relay with --allow-evaluate to permit it.")
                if op not in SAFE_OPS and op not in EVAL_OPS:
                    raise ValueError(f"unknown op '{op}'")
                results.append({"op": op, "ok": True, "body": getattr(self, "op_" + op)(o)})
            except Exception as ex:
                results.append({"op": op, "ok": False, "error": f"{type(ex).__name__}: {ex}"})
                self.log(f"   ! {ex}")
                if req.get("stop_on_error", True):
                    break
        self.last_request = time.time()
        self.mb.write(f"res/{name}", {"id": rid, "results": results, "state": self.state()}, f"relay: res {rid}")
        self.done.add(name)

    def poll(self):
        pending = [n for n in self.mb.list("req") if n.endswith(".json") and n not in self.done]
        if pending:
            answered = set(self.mb.list("res"))
            for n in pending:
                if n in answered:
                    self.done.add(n)
                else:
                    self.handle_request(n)

    def heartbeat(self, force=False):
        if force or time.time() - self.last_status > self.a.heartbeat:
            self.mb.write("status.json", self.state(), "relay: status")
            self.last_status = time.time()

    def run(self):
        self.log(f"PYTHA DAP relay {VERSION}")
        self.log(f"  mailbox : {self.a.repo} @ {self.a.branch}")
        self.log(f"  PYTHA   : {self.a.host}:{self.a.port}   plugins: {self.plugins}")
        self.log(f"  evaluate: {'ALLOWED (Lua can run in PYTHA)' if self.a.allow_evaluate else 'off (read-only)'}"
                 f"   auto-continue after {self.auto_continue:g} s stopped")
        self.log("  Ctrl+C to stop.\n")
        self.done = set(self.mb.list("res"))     # never re-run old requests after a restart
        self.heartbeat(force=True)
        next_poll = 0
        try:
            while True:
                self.pump_events(block=0.2)
                self.flush_output()
                if self.stopped and self.auto_continue > 0 and time.time() - self.last_request > self.auto_continue:
                    self.log("  no request while stopped -> auto-continue")
                    try:
                        self._resume("continue", {"wait": 0})
                    except Exception as ex:
                        self.log(f"   ! {ex}")
                    self.event("auto_continued", {"after_s": self.auto_continue})
                if time.time() >= next_poll:
                    try:
                        self.poll()
                        self.heartbeat()
                    except Exception as ex:
                        self.log(f"  mailbox error: {ex}")
                    next_poll = time.time() + (self.a.poll_stopped if self.stopped else self.a.poll)
                if self.a.once and not self.stopped:
                    break
        except KeyboardInterrupt:
            self.log("\nstopping...")
        finally:
            try:
                if self.dap:
                    self.op_detach({})
            except Exception:
                pass
            try:
                self.mb.write("status.json", dict(self.state(), stopped_relay=True), "relay: stopped")
            except Exception:
                pass


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    st = sub.add_parser("set-token", help="store a GitHub fine-grained token (encrypted for this Windows user)")
    st.add_argument("--token-file", default=default_token_file())
    r = sub.add_parser("run", help="run the relay")
    r.add_argument("--repo", required=True, help="owner/name of the mailbox repo")
    r.add_argument("--branch", default="main")
    r.add_argument("--host", default="127.0.0.1")
    r.add_argument("--port", type=int, default=4711)
    r.add_argument("--plugins", default=r"%APPDATA%\PYTHA26.0\plugins")
    r.add_argument("--allow-evaluate", action="store_true", help="permit evaluate/setVariable (runs Lua in PYTHA)")
    r.add_argument("--auto-continue", type=float, default=45, help="seconds stopped without a request before continuing (0 = never)")
    r.add_argument("--poll", type=float, default=3, help="mailbox poll interval while running (s)")
    r.add_argument("--poll-stopped", type=float, default=1.5, help="poll interval while PYTHA is stopped (s)")
    r.add_argument("--heartbeat", type=float, default=300)
    r.add_argument("--token-file", default=default_token_file())
    r.add_argument("--api", default="https://api.github.com", help=argparse.SUPPRESS)
    r.add_argument("--once", action="store_true", help=argparse.SUPPRESS)
    a = ap.parse_args(argv)

    if a.cmd == "set-token":
        import getpass
        tok = getpass.getpass("GitHub fine-grained token (Contents: read and write, mailbox repo only): ").strip()
        save_token(tok, a.token_file)
        print("saved to", a.token_file, "(encrypted for this Windows user)" if os.name == "nt" else "")
        return
    try:
        token = load_token(a.token_file)
    except FileNotFoundError:
        sys.exit("No token yet. Run:  python relay.py set-token")
    Relay(a, Mailbox(a.repo, a.branch, token, a.api)).run()


if __name__ == "__main__":
    main()
