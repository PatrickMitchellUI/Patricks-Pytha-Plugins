"""End-to-end test: dapmail (session) -> fake GitHub -> relay.py -> fake PYTHA debugger.

    python3 -I bridge/dap-relay/tests/test_bridge.py
"""
import contextlib
import io
import os
import sys
import tempfile
import threading
import time
import types

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
TMP = tempfile.mkdtemp(prefix="dapbridge-")
os.environ["HOME"] = TMP
os.environ["DAPMAIL_POLL"] = "0.25"
sys.path[:0] = [HERE, ROOT, os.path.join(ROOT, "skill", "pytha-dap-bridge", "scripts")]

import mocks      # noqa: E402
import relay      # noqa: E402
import dapmail    # noqa: E402

fails = []
checks = 0


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        fails.append(msg)
        print("FAIL:", msg)


def cli(*argv):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        dapmail.main(["--repo", "o/mailbox", "--branch", "dap", "--timeout", "20", *argv])
    return out.getvalue()


# --- plugins folder on the "production PC" --------------------------------------------------
plugins = os.path.join(TMP, "plugins")
os.makedirs(os.path.join(plugins, "Door Gap Wizard"))
with open(os.path.join(plugins, "Door Gap Wizard", "main_file.lua"), "w") as f:
    f.write("\n".join(f"-- line {i}" for i in range(1, 301)))
with open(os.path.join(TMP, "secret.txt"), "w") as f:
    f.write("not for the session")

gh = mocks.FakeGitHub()
py = mocks.FakePytha()
os.environ["DAPMAIL_API"] = gh.url

# --- session: create the mailbox branch -----------------------------------------------------
gh.branches["main"]["README.md"] = b"mailbox repo"
out = cli("setup")
check('"ready": true' in out and "dap" in gh.branches, "setup creates the mailbox branch")

# --- production PC: start the relay ---------------------------------------------------------
relay_log = []
args = types.SimpleNamespace(repo="o/mailbox", branch="dap", host="127.0.0.1", port=py.port, plugins=plugins,
                             allow_evaluate=False, auto_continue=45, poll=0.25, poll_stopped=0.25,
                             heartbeat=300, once=False)
R = relay.Relay(args, relay.Mailbox("o/mailbox", "dap", None, gh.url), log=relay_log.append)
threading.Thread(target=R.run, daemon=True).start()
time.sleep(0.5)
check("status.json" in gh.files("dap"), "relay writes a heartbeat on start")

out = cli("status")
check("not attached" in out and "evaluate off" in out, "status before attach")

# --- attach with a breakpoint ---------------------------------------------------------------
out = cli("attach", "--break", "Door Gap Wizard/main_file.lua:245")
check("attached" in out, "attach")
bp_path = os.path.join(plugins, "Door Gap Wizard", "main_file.lua")
check(py.breakpoints.get(bp_path) == [{"line": 245}], "breakpoint path mapped into the plugins folder")
check([c for c, _ in py.log][:4] == ["initialize", "attach", "setBreakpoints", "configurationDone"],
      "DAP handshake order: initialize, attach, breakpoints, configurationDone")

out = cli("break", "Door Gap Wizard/main_file.lua", "120,245", "--cond", "#others > 0")
check("break Door Gap Wizard/main_file.lua: 120, 245" in out, "break with condition")
check(py.breakpoints[bp_path][0].get("condition") == "#others > 0", "condition passed through")

# --- the user runs the plugin; it hits the breakpoint ---------------------------------------
py.hit_breakpoint(245)
out = cli("wait")
check("STOPPED (breakpoint)" in out and "find_carcass  Door Gap Wizard/main_file.lua:245" in out,
      "stop event arrives with stack, paths shown relative to plugins")
check("pad = 200" in out and "others = table: 0x1  (ref 101)" in out, "snapshot carries locals")

out = cli("vars", "101")
check("{min=..., max=...}" in out, "expand a table by ref")

out = cli("next")
check("stopped again" in out and ":246" in out, "step returns the new stop in one round trip")

out = cli("source", "Door Gap Wizard/main_file.lua", "244", "246")
check("245: -- line 245" in out and "(300 lines)" in out, "source read from the production plugins folder")

out = cli("source", "../secret.txt")
check("ERROR" in out and "secret" not in out.split("ERROR")[-1].split("\n")[1:2].__str__() and "inside the plugins folder" in out,
      "source refuses files outside the plugins folder")

out = cli("eval", "pytha.delete_element(x)")
check("ERROR" in out and "--allow-evaluate" in out and py.count("evaluate") == 0,
      "evaluate refused (and never reaches PYTHA) without --allow-evaluate")

out = cli("cont")
check("resumed" in out and py.count("continue") == 1, "continue")

# --- logpoint output ------------------------------------------------------------------------
py.logpoint("part 3 of 6, type = part")
time.sleep(2.6)                       # relay batches output for 2 s
out = cli("wait")
check("part 3 of 6, type = part" in out, "logpoint output arrives as an event")

# --- auto-continue so production PYTHA is never left frozen ---------------------------------
cli("raw", '{"ops":[{"op":"config","auto_continue":1}]}')
before = py.count("continue")
py.hit_breakpoint(250)
time.sleep(2.5)
out = cli("events")
check("STOPPED" in out and "auto_continued" in out and py.count("continue") == before + 1,
      "relay continues by itself when nobody answers a stop")

# --- evaluate allowed when the relay is started with --allow-evaluate -------------------------
cli("raw", '{"ops":[{"op":"config","auto_continue":45}]}')
args.allow_evaluate = True
py.hit_breakpoint(245)
cli("wait")
out = cli("eval", "#others")
check("= <#others>" in out and py.count("evaluate") == 1, "evaluate works when allowed")
args.allow_evaluate = False

# --- unknown op, detach, no re-run of old requests ------------------------------------------
out = cli("raw", '{"ops":[{"op":"format_c_drive"}]}')
check("unknown op" in out, "unknown ops refused")

out = cli("detach")
check("detached" in out and py.count("disconnect") == 1, "detach resumes and disconnects")
check(py.count("continue") >= before + 2, "detach continued the stopped plugin first")

n_req = len([p for p in gh.files("dap") if p.startswith("req/")])
R2 = relay.Relay(args, relay.Mailbox("o/mailbox", "dap", None, gh.url), log=lambda *_: None)
R2.done = set(R2.mb.list("res"))
R2.poll()
check(py.count("initialize") == 1, f"a restarted relay does not replay old requests ({n_req} in mailbox)")

print(f"{checks - len(fails)}/{checks} checks passed; fake GitHub saw {gh.requests} API calls, {gh.commits} commits")
sys.exit(1 if fails else 0)
