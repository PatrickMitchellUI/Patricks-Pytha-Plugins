<p align="center">
  <img src="assets/Pats_Pytha_Plugins.png" alt="Patrick's Pytha Plugins: Make Pytha Work" width="640">
</p>

<p align="center">
  A collection of vibe-coded plugins and tools that make PYTHA work better for joinery and shopfitting.
</p>

<p align="center">
  <img alt="PYTHA V26" src="https://img.shields.io/badge/PYTHA-V26-ffd400?labelColor=222">
  <img alt="Lua 5.3" src="https://img.shields.io/badge/Lua-5.3-2c2d72?labelColor=222">
  <img alt="Python 3" src="https://img.shields.io/badge/Python-3-0b8ac9?labelColor=222">
</p>

---

## Contents

| Name | What it does | Version | Safety Level |
|---|---|:---:|:---:|
| [**Door Gap Wizard**](plugins/Door%20Gap%20Wizard/) | Sets the gaps between doors and drawer fronts, and the reveals to the carcass, in one live dialog | v0.4.1 | ✅ |
| [**Box to Cabinet Run**](plugins/Box%20to%20Cabinet%20Run/) | Splits a block into a run of cabinets on one kicker and one benchtop, each cabinet configurable | v1.1 | ❌ |
| [**Block to Standard Kicker**](plugins/Block%20to%20Standard%20Kicker/) | Turns a block into a toe-kick ladder frame with L-shaped ribs, named for Type Automatic | v1.0 | ✅ |
| [**Block to Joinery Wall**](plugins/Block%20to%20Joinery%20Wall/) | Turns a block into a framed stud wall with optional face skins and holes through the ribs | v1.0 | ✅ |
| [**Cube to 6-Sided Box**](plugins/Cube%20to%206-Sided%20Box/) | Turns a cube into a six-panel carcass with a choice of which panels run full size | v1.0 | 🤏🏼 |
| [**DAP Relay**](tools/dap-relay/) | Links a Claude session to PYTHA's Lua debugger on another PC, through GitHub, with nothing installed but one Python file | v0.1 | – |

**Safety Level:** ✅ Used in Production · 🤏🏼 Use With Caution · ❌ Buggy / Unsafe For Production · – Not yet rated

---|---|---|
| [**Door Gap Wizard**](plugins/Door%20Gap%20Wizard/) | Sets the gaps between doors and drawer fronts, and the reveals to the carcass, in one live dialog | v0.4.1, in use on V26 |
| [**Box to Cabinet Run**](plugins/Box%20to%20Cabinet%20Run/) | Splits a block into a run of cabinets on one kicker and one benchtop, each cabinet configurable | v1.1, not yet tried in PYTHA |
| [**Block to Standard Kicker**](plugins/Block%20to%20Standard%20Kicker/) | Turns a block into a toe-kick ladder frame with L-shaped ribs, named for Type Automatic | v1.0 |
| [**Block to Joinery Wall**](plugins/Block%20to%20Joinery%20Wall/) | Turns a block into a framed stud wall with optional face skins and holes through the ribs | v1.0, latest fixes not yet tried in PYTHA |
| [**Cube to 6-Sided Box**](plugins/Cube%20to%206-Sided%20Box/) | Turns a cube into a six-panel carcass with a choice of which panels run full size | v1.0 |
| [**DAP Relay**](tools/dap-relay/) | Links a Claude session to PYTHA's Lua debugger on another PC, through GitHub, with nothing installed but one Python file | v0.1, tested offline |

---

## Plugins

### Door Gap Wizard

Select a run of doors or drawer fronts and set the gaps between them. Panels
grow or shrink about their own centre at the joints, and the open edges are set
to a reveal **measured from the carcass behind them**, which the plugin finds by
itself.

- **Presets:** *Shop standard* (1.5 between, 1.5 to the carcass), *Tight*, *Wide*, or *Custom*
- **Open edges:** *Half the gap*, *Flush*, or a custom reveal for ends and top / bottom
- **Live preview:** every change applies straight away; *Back to original* undoes it all
- **Edit later:** select any panel of the set and press *Edit* to reopen the whole set
- **No drift:** gaps are always worked out from the drawn sizes, so repeated changes never add up

Gap the fronts **before** running Type automatic or adding handles: resizing
scales the part, which would distort existing machining.

[Full notes →](plugins/Door%20Gap%20Wizard/README.md)

### Box to Cabinet Run

Pick a block and divide it into a run of cabinets that always adds up exactly,
with no gaps. Widening one cabinet takes the width from its neighbours.

- **Shared:** one continuous kicker (a rib at every cabinet joint and both ends) and one benchtop
- **Per cabinet:** width, front type (open, left or right door, double door, drawer) and shelves
- **Thicknesses:** carcass, door and benchtop set separately
- **Edit later:** select the run and press *Edit* to reopen it with its own settings

Known gap: its part names (`End`, `Door LH` …) don't yet match the shop's Type
Automatic library (`End_LH`, `End_RH`, `Door_LH` …), so drilling rules won't
fire on it until they're renamed.

[Full notes →](plugins/Box%20to%20Cabinet%20Run/README.md)

### Block to Standard Kicker

Pick a block and its front face, and get the shop's standard toe-kick ladder
frame: a two-layer front rail running the full length, a back rail, and
L-shaped end and internal ribs (webs stop 10 mm off the floor, 90 mm feet).

- **Settings:** number of internal rails, toe-kick setback, front face thickness
- **Type Automatic ready:** parts are named `Kicker_Front_Face`, `Kicker_End_LH_Web` …, so screw rules fire on names alone

[Full notes →](plugins/Block%20to%20Standard%20Kicker/README.md)

### Block to Joinery Wall

Pick a block and get a framed joinery wall in 16.5 mm material: top and
bottom plates, evenly spaced ribs, optional front and back skins (each with
its own thickness), and optional holes through the ribs for services.

- **Rib holes:** size, quantity and position (top, middle, bottom, spread), always clear of the plates
- **Edit later:** select the wall and press *Edit* to reopen it with its own settings

[Full notes →](plugins/Block%20to%20Joinery%20Wall/README.md)

### Cube to 6-Sided Box

Pick a cube, click its front face, and get six panels at your board thickness.
Tick which pairs run full size (top/bottom, sides, front/back); the jointing
order always works out without clashes. Settings are remembered between runs.

[Full notes →](plugins/Cube%20to%206-Sided%20Box/README.md)

---

## Tools

### DAP Relay: remote Lua debugging

PYTHA V26 has a Lua debug server, but it only listens on the PC running PYTHA.
The relay is a single standard-library Python file that runs on that PC. It
connects to the debugger locally and swaps messages with a Claude session
through a private GitHub "mailbox" repo.

```
PYTHA (127.0.0.1:4711) ⇄ relay.py ⇄ GitHub mailbox repo ⇄ Claude session (pytha-dap-bridge skill)
```

- **Nothing installed:** no Claude on the production PC, and nothing listening on the network
- **Read-only by default:** running Lua inside PYTHA needs `--allow-evaluate`
- **Never left frozen:** PYTHA auto-continues after 45 s stopped with no request
- **Visible:** every request is printed in the relay window; closing it detaches

[Setup and options →](tools/dap-relay/README.md) · [Session skill →](tools/dap-relay/skill/pytha-dap-bridge/SKILL.md)

---

## Installing a plugin

1. Download the plugin's folder from `plugins/` (e.g. `plugins/Door Gap Wizard/`).
2. Copy it into your PYTHA plugins folder, usually
   `%APPDATA%\PYTHA26.0\plugins\`. `main_file.lua` and `config.xml` must sit
   directly inside the plugin's folder.
3. Restart PYTHA. The plugin appears under **Plug-Ins**.

Every `config.xml` targets PYTHA **26.0**. On another version, change
`<pytha-version>` to match, or the plugin won't load.

## Repository layout

```
plugins/                 PYTHA Lua plugins, one folder each (config.xml + main_file.lua + README)
tools/dap-relay/         debugger relay, its session skill, and end-to-end tests
tests/                   plugin tests that run outside PYTHA against a stub of its API
assets/                  images
```

## Testing

The plugins are tested outside PYTHA against a small stub of its Lua API, and the
relay against a fake GitHub and a fake PYTHA debugger:

```bash
lua5.3 tests/check_door_gaps.lua                 # Door Gap Wizard: 66 checks
lua5.3 tests/check_cabinet_run.lua               # Box to Cabinet Run: 20 checks
python3 -I tools/dap-relay/tests/test_bridge.py  # DAP relay end to end: 23 checks
```

A clean test run doesn't prove PYTHA will load a file. Each plugin's README
lists what has actually been checked inside PYTHA.

---

<p align="center"><sub>Independent plugins for PYTHA 3D CAD. PYTHA is a product of PYTHA Lab GmbH.</sub></p>
