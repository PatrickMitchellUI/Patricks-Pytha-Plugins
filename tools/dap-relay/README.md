# PYTHA DAP relay (v0.1)

Lets a Claude session (in the cloud) debug PYTHA Lua plugins on the production PC
**without installing Claude there**. The relay is one standard-library Python file.

```
PYTHA V26 Lua debug server      relay.py (this PC)        GitHub mailbox repo         Claude session
127.0.0.1:4711  <---- DAP ---->  polls, never listens  <--->  req/ res/ ev/ files  <--->  dapmail.py (skill)
```

Nothing on the PC accepts connections. The relay connects out to PYTHA on
localhost and out to `api.github.com`, and only while its window is open.

## What the session can and can't do

| Allowed by default | Off unless you start with `--allow-evaluate` |
|---|---|
| Set breakpoints, conditional breakpoints and logpoints | `evaluate`: run Lua in the stopped frame |
| Call stack, locals, upvalues, expand tables | `setVariable`: change a value |
| Step over / into / out, continue, pause | |
| Read plugin source (`.lua .xml .txt .xlf` inside the plugins folder only) | |

- **PYTHA is never left frozen.** If execution is stopped and no request arrives
  for 45 s (`--auto-continue`), the relay continues by itself.
- Every request is printed in the relay window before it runs.
- Ctrl+C (or closing the window) resumes PYTHA if needed, detaches and exits.
- Old requests are never replayed when the relay restarts.

## One-time setup

1. **Mailbox repo.** On GitHub create a new **private, empty** repo
   `PatrickMitchellUI/pytha-dap-mailbox`. A separate repo means the token below
   can't touch any of your other repos.
2. **Token for the relay.** GitHub → Settings → Developer settings →
   Fine-grained tokens → Generate:
   - Repository access: **Only select repositories → pytha-dap-mailbox**
   - Permissions: **Contents: Read and write** (nothing else)
   - Expiry: 30–90 days
3. **Store it on the production PC** (encrypted for your Windows user, DPAPI):
   ```
   python relay.py set-token
   ```
   It goes to `%LOCALAPPDATA%\PythaDapRelay\token.bin`. Delete that file to revoke
   locally; revoke the token on GitHub to revoke everywhere.
4. **Enable the debugger in PYTHA:** Settings → Developer → **Enable Lua
   Debugger** (port 4711). It only listens on localhost.

## Each debugging session

1. Double-click **Start PYTHA DAP Relay.cmd** (leave the window open).
2. In Claude, ask it to debug the plugin. It attaches, sets breakpoints and
   tells you when to run the plugin. Only plugins started **after** attaching
   can be debugged; VS Code can't be attached at the same time (one client).
3. While stopped, PYTHA's window is frozen (normal for any debugger) until Claude
   steps or continues, or the 45 s auto-continue kicks in.
4. Close the relay window when done.

## Options

```
python relay.py run --repo OWNER/NAME [--branch main] [--port 4711]
    [--plugins "%APPDATA%\PYTHA26.0\plugins"] [--allow-evaluate]
    [--auto-continue 45] [--poll 3] [--poll-stopped 1.5]
```

Each step takes a few seconds (GitHub round trip). Logpoints are the gentlest
way to trace a plugin because they never stop PYTHA.

## Tested

`tests/test_bridge.py` (run from the repo root: `python3 -I tools/dap-relay/tests/test_bridge.py`) runs the session client, the relay, a fake GitHub contents
API and a fake PYTHA debug server end to end (23 checks). Not yet run against
real GitHub or real PYTHA.
