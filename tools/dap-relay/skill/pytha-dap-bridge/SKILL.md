---
name: pytha-dap-bridge
description: Debug PYTHA Lua plugins live on the production PC through the GitHub-mailbox DAP relay (breakpoints, stack, locals, stepping, logpoints). Use when a PYTHA plugin errors or misbehaves in V26 and the relay is running.
---

# PYTHA DAP bridge

PYTHA V26 has a Lua debug server (DAP, `127.0.0.1:4711`) that only listens on
the PC running PYTHA. That PC is a **production** machine with no Claude on
it. `relay.py` (run by the user on that PC) bridges the debug server to
a GitHub "mailbox" repo; this skill's `scripts/dapmail.py` talks to the same
mailbox from the session.

```
PYTHA <-DAP-> relay.py (production PC) <-GitHub contents API-> mailbox repo <-gh api-> dapmail.py (here)
```

Each request is a round trip of a few seconds.

## Before the first call

1. **Repo access.** Default mailbox: `PatrickMitchellUI/pytha-dap-mailbox`,
   branch `main` (override with `--repo/--branch` or `DAPMAIL_REPO`/`DAPMAIL_BRANCH`).
   Attach it to the session with `add_repo` (access `push`) if `gh api` can't see it.
2. **First time only:** `python3 scripts/dapmail.py setup`. This creates the
   README on an empty repo.
3. **Check the relay is running:** `python3 scripts/dapmail.py status`. No reply
   within the timeout means it isn't running. Ask the user to double-click
   **Start PYTHA DAP Relay.cmd** and to check Settings → Developer → Enable Lua
   Debugger. Setup steps for the PC are in `assets/README.md`. If he needs the
   relay files, send `assets/relay.py`, `assets/Start PYTHA DAP Relay.cmd` and
   `assets/README.md`.

## Workflow

```bash
D="python3 <skill-dir>/scripts/dapmail.py"
$D attach --break "Door Gap Wizard/main_file.lua:245"   # paths relative to the plugins folder
# -> tell the user: "attached, run the plugin now"
$D wait --timeout 120          # blocks until a stop / logpoint output / exit event
$D vars 101                    # expand a table shown as (ref 101)
$D next | in | out | cont      # steps return the next stop in the same reply
$D source "Door Gap Wizard/main_file.lua" 230 260       # the code exactly as installed there
$D break "Door Gap Wizard/main_file.lua" 120,245 --cond "#others == 0"
$D break "Door Gap Wizard/main_file.lua" 250 --log "edge {a} lo={lo} hi={hi}"   # logpoint: never stops
$D events                      # anything not yet seen
$D detach                      # ALWAYS at the end
```

`snap`, `stack`, `pause`, `clear PATH`, `eval EXPR [--frame ID]`, `raw JSON` and
`--json` (raw output) also exist; see `--help`.

## Rules: this is a production PC

- **PYTHA's window is frozen while stopped.** Keep stops short: read what you
  need, then `cont`. The relay auto-continues after 45 s without a request.
  Don't let analysis stall a stop; continue first, then think.
- **Prefer logpoints** (`--log`) for tracing values across a run. They never stop PYTHA.
- **`eval` is off by default** and should stay off. Ask the user to restart the
  relay with `--allow-evaluate` only when stack/locals can't answer the question,
  and say why. Even then, never evaluate anything that changes the model, files
  or settings (no `pytha.create_*`, `delete_*`, `set_*`, `pyio.save_*`, etc.).
  Read-only expressions only.
- Only plugins **started after attach** can be debugged. Attach first, then ask
  the user to run the plugin. VS Code can't be attached at the same time.
- **Always `detach` when done.** It continues PYTHA if it's stopped.
- Fixes go into the plugin source in Patricks-Pytha-Plugins (`plugins/`) and
  ship as a zip as usual. The bridge is for looking, not patching production.

## Troubleshooting

| Symptom | Cause |
|---|---|
| `status` times out | relay not running, or its token expired (relay window shows GitHub 401) |
| `attach` error "connection refused" | Enable Lua Debugger is off, or VS Code is attached |
| breakpoint never hits | plugin was started before attach, or the path doesn't match the installed folder: check with `source PATH 1 5` |
| `eval` → PermissionError | relay started without `--allow-evaluate` (by design) |
| `auto_continued` event | nobody answered a stop within the auto-continue window |
