"""Test doubles for the DAP bridge: a GitHub contents API and PYTHA's Lua debug server."""
import base64
import hashlib
import json
import socket
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs


# ---------------------------------------------------------------------------------------------
# GitHub: repos/{o}/{r}, git/ref/heads/{b}, git/refs, contents/{path}?ref=  (GET/PUT)
# ---------------------------------------------------------------------------------------------
class FakeGitHub:
    def __init__(self, default_branch="main"):
        self.lock = threading.Lock()
        self.default = default_branch
        self.branches = {default_branch: {}}      # branch -> {path: bytes}
        self.commits = 0
        self.requests = 0
        gh = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def _send(self, code, obj=None):
                data = json.dumps(obj).encode() if obj is not None else b""
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

            def _body(self):
                n = int(self.headers.get("Content-Length") or 0)
                return json.loads(self.rfile.read(n)) if n else {}

            def do_GET(self):
                gh.requests += 1
                u = urlparse(self.path)
                parts = u.path.strip("/").split("/")
                if len(parts) == 3 and parts[0] == "repos":
                    return self._send(200, {"default_branch": gh.default, "private": True})
                if parts[3:5] == ["git", "ref"]:
                    b = "/".join(parts[6:])
                    if b in gh.branches:
                        return self._send(200, {"object": {"sha": gh.head(b)}})
                    return self._send(404, {"message": "Not Found"})
                if parts[3] == "contents":
                    path = "/".join(parts[4:])
                    b = parse_qs(u.query).get("ref", [gh.default])[0]
                    files = gh.branches.get(b)
                    if files is None:
                        return self._send(404, {"message": "No commit found for the ref"})
                    with gh.lock:
                        if path in files:
                            return self._send(200, {"type": "file", "name": path.split("/")[-1], "path": path,
                                                    "sha": gh.sha(files[path]),
                                                    "content": base64.encodebytes(files[path]).decode(),
                                                    "encoding": "base64"})
                        kids = [p for p in files if p.startswith(path + "/") and "/" not in p[len(path) + 1:]]
                        if kids:
                            return self._send(200, [{"type": "file", "name": p.split("/")[-1], "path": p,
                                                     "sha": gh.sha(files[p])} for p in kids])
                    return self._send(404, {"message": "Not Found"})
                self._send(404, {"message": "Not Found"})

            def do_PUT(self):
                gh.requests += 1
                parts = urlparse(self.path).path.strip("/").split("/")
                path = "/".join(parts[4:])
                body = self._body()
                b = body.get("branch", gh.default)
                with gh.lock:
                    files = gh.branches.get(b)
                    if files is None:
                        return self._send(404, {"message": "Branch not found"})
                    if path in files and body.get("sha") != gh.sha(files[path]):
                        return self._send(409, {"message": "sha mismatch"})
                    if path not in files and body.get("sha"):
                        return self._send(422, {"message": "sha given for new file"})
                    files[path] = base64.b64decode(body["content"])
                    gh.commits += 1
                self._send(201, {"content": {"path": path, "sha": gh.sha(files[path])}})

            def do_POST(self):
                gh.requests += 1
                body = self._body()
                b = body["ref"].split("refs/heads/")[1]
                with gh.lock:
                    src = next(k for k, v in gh.branches.items() if gh.head(k) == body["sha"])
                    gh.branches[b] = dict(gh.branches[src])
                self._send(201, {"ref": body["ref"]})

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), H)
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    @staticmethod
    def sha(data):
        return hashlib.sha1(data).hexdigest()

    def head(self, branch):
        files = self.branches[branch]
        return hashlib.sha1(json.dumps(sorted((k, self.sha(v)) for k, v in files.items())).encode()).hexdigest()

    def files(self, branch="main"):
        return sorted(self.branches.get(branch, {}))


# ---------------------------------------------------------------------------------------------
# PYTHA's embedded Lua DAP server (behaviour from the official "Debugging with VS Code" page)
# ---------------------------------------------------------------------------------------------
class FakePytha:
    def __init__(self):
        self.srv = socket.socket()
        self.srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.srv.bind(("127.0.0.1", 0))
        self.srv.listen(1)
        self.port = self.srv.getsockname()[1]
        self.conn = None
        self.log = []                 # (command, arguments)
        self.breakpoints = {}         # path -> [bp]
        self.line = 245
        self.lock = threading.Lock()
        threading.Thread(target=self._serve, daemon=True).start()

    def _serve(self):
        while True:
            conn, _ = self.srv.accept()
            if self.conn is not None:          # one client at a time, like PYTHA
                conn.close()
                continue
            self.conn = conn
            threading.Thread(target=self._read, args=(conn,), daemon=True).start()

    def send(self, msg):
        body = json.dumps(msg).encode()
        with self.lock:
            if self.conn:
                self.conn.sendall(b"Content-Length: %d\r\n\r\n" % len(body) + body)

    def event(self, name, body=None):
        self.send({"type": "event", "event": name, "body": body or {}, "seq": 0})

    def _read(self, conn):
        buf = b""
        while True:
            chunk = conn.recv(65536)
            if not chunk:
                self.conn = None
                return
            buf += chunk
            while b"\r\n\r\n" in buf:
                head, rest = buf.split(b"\r\n\r\n", 1)
                n = int(head.split(b":")[1])
                if len(rest) < n:
                    break
                msg, buf = json.loads(rest[:n]), rest[n:]
                self._handle(msg)

    def _handle(self, m):
        c, a = m["command"], m.get("arguments", {})
        self.log.append((c, a))
        ok, body = True, {}
        if c == "initialize":
            body = {"supportsConfigurationDoneRequest": True, "supportsConditionalBreakpoints": True,
                    "supportsLogPoints": True, "supportsSetVariable": True, "supportsEvaluateForHovers": True}
        elif c == "setBreakpoints":
            self.breakpoints[a["source"]["path"]] = a["breakpoints"]
            body = {"breakpoints": [{"verified": True, "line": b["line"]} for b in a["breakpoints"]]}
        elif c == "threads":
            body = {"threads": [{"id": 1, "name": "Lua"}]}
        elif c == "stackTrace":
            path = next(iter(self.breakpoints), "C:/plugins/x/main_file.lua")
            body = {"stackFrames": [{"id": 1, "name": "find_carcass", "line": self.line, "source": {"path": path}},
                                    {"id": 2, "name": "prepare", "line": 341, "source": {"path": path}},
                                    {"id": 3, "name": "main", "line": 760, "source": {"path": path}}][: a.get("levels", 20)]}
        elif c == "scopes":
            body = {"scopes": [{"name": "Locals", "variablesReference": 100}, {"name": "Upvalues", "variablesReference": 200}]}
        elif c == "variables":
            ref = a["variablesReference"]
            body = {"variables": {
                100: [{"name": "pad", "value": "200", "type": "number"},
                      {"name": "others", "value": "table: 0x1", "type": "table", "variablesReference": 101}],
                101: [{"name": "1", "value": "{min=..., max=...}", "type": "table"}],
                200: [{"name": "SEARCH_DIST_MM", "value": "100", "type": "number"}]}.get(ref, [])}
        elif c == "evaluate":
            body = {"result": f"<{a['expression']}>", "type": "string", "variablesReference": 0}
        elif c in ("continue", "next", "stepIn", "stepOut", "pause"):
            body = {"allThreadsContinued": True} if c == "continue" else {}
        elif c in ("attach", "configurationDone", "disconnect", "setVariable"):
            body = {}
        else:
            ok = False
        self.send({"type": "response", "request_seq": m["seq"], "success": ok, "command": c, "body": body,
                   "message": None if ok else "unsupported", "seq": 0})
        if c in ("next", "stepIn", "stepOut"):
            self.line += 1
            threading.Timer(0.1, lambda: self.event("stopped", {"reason": "step", "threadId": 1})).start()
        elif c == "pause":
            threading.Timer(0.1, lambda: self.event("stopped", {"reason": "pause", "threadId": 1})).start()
        elif c == "continue":
            self.event("continued", {"threadId": 1})

    # simulate the user running the plugin in PYTHA
    def hit_breakpoint(self, line=245):
        self.line = line
        self.event("stopped", {"reason": "breakpoint", "threadId": 1})

    def logpoint(self, text):
        self.event("output", {"category": "console", "output": text + "\n"})

    def count(self, command):
        return sum(1 for c, _ in self.log if c == command)
