# Block to Joinery Wall

Selects a reference block (Length × Depth × Height) and rebuilds it as
a framed joinery wall (16.5mm carcass by default, or 18 / 25 / 33 /
any custom thickness): top/bottom plates, ribs,
optional face skins, and optional pass-through holes in the ribs.
Supports full per-instance editing (re-select an existing wall to
reopen it with its own remembered settings).

## Install

Copy this folder into `PYTHA-Settings-Directory\plugins\`. Because
this plugin has an **Edit Extension** (see below), `config.xml` must
sit alongside `main_file.lua` — it won't be auto-generated the way a
function-only plugin's would be.

## Use

1. Select a reference block. No face pick needed — whichever
   horizontal axis is *shorter* is treated as depth, the other as
   length (a wall is reliably much longer than it is deep).
2. A live-preview dialog opens with:
   - **Carcass thickness** — thickness of the top plate, bottom plate
     and every rib. Pick 16.5, 18, 25 or 33 (two 16.5 sheets) from the
     list, or **Custom** and type any size in the box beside it. The
     face skins keep their own thicknesses.
   - **Number of ribs** — vertical members between the plates (0 =
     bare top/bottom plate pair). Ribs sit at both ends flush with the
     plates, plus evenly spaced between, matching standard stud-wall
     framing.
   - **Front face** on/off + thickness, **Back face** on/off +
     thickness — independent skins, sitting *within* the block's
     depth (the frame shrinks to make room, never exceeding the
     original envelope).
   - **Holes in ribs** on/off + size + quantity + location (Top /
     Middle / Bottom / Spread) — pass-through holes drilled through
     each rib's *thickness* (not its depth), always clearing
     the top/bottom plates by at least 100mm regardless of location.
3. To **edit** an existing wall later: select its group and re-run
   the plugin's edit action — it reopens the dialog with that wall's
   own settings, not the last-used global defaults.

## Holes — how they're actually cut

PYTHA doesn't cut holes via boolean subtraction. Confirmed against the
Pegboard plugin: you build a 2D cross-section as a set of "loops" (an
outer boundary plus one inner loop per hole, each hole two points
bulged into a full circle via `{angle=-180, segments=-24}`), then
extrude it into a solid with `pytha.create_profile`. Each rib's
cross-section is built in the depth×height plane and extruded along
the length axis by its own 16.5mm thickness, so holes run through the
thickness as intended. Ribs with no holes still use the plain
`pytha.create_block()` path.

## Editing / per-instance history

Adopted directly from the Pegboard plugin's pattern:

- `build_wall()` calls `pytha.set_element_history(data.group, data,
  "wall_history")` on every rebuild.
- `edit_wall(element)` reads that history back via
  `pytha.get_element_history()`, reopens the dialog, and rebuilds —
  wired into `config.xml` as an `<extension type="edit">` with id
  `wall_history`.
- A **separate** global channel (`pyio.save_values` /
  `load_values`, key `block_to_joinery_wall_settings`) seeds sensible
  defaults for a *new* wall — the same dual-persistence split Pegboard
  itself uses (`default_dimensions` vs `pegboard_history`).
- `default_data` + `merge_data()` mean a field added later won't break
  editing walls created before it existed: a wall saved before the
  carcass-thickness option reopens at 16.5mm. Each run starts from a
  fresh copy of `default_data` (v1.1), so one wall's settings can't leak
  into the next run or into an older wall being edited.

## Test

```
lua5.3 tests/check_joinery_wall.lua    # from the repo root; 16 checks (carcass thickness, presets, Custom, old walls, layout)
```

## Grouping

All parts are grouped via `pytha.create_group(data.parts)`, named
`Wall <L>L`. Group deletion on rebuild goes through
`pytha.get_group_members(data.group)`, matching Pegboard exactly
rather than deleting the group element directly.

## Notes / assumptions worth checking

1. No front-face pick is done — "front" is arbitrarily the min side of
   the depth axis. If backwards once built, just swap which
   toggle/thickness you're using for which physical side.
2. Front/back skins span the full height, over the plates too — the
   standard way a skin panel wraps a stud frame.
3. Rib count wasn't in the original spec but was added since ribs
   can't be built without one.
4. Hole **location** clusters the requested quantity within a third of
   the rib's usable height (Top/Bottom = top/bottom third, Middle =
   centre third, Spread = the full usable height) — an interpretation,
   not a documented standard.
5. **Remaining guess**: which direction `create_profile`'s signed
   thickness extrudes. If a rib appears offset by its own thickness,
   flip the sign passed to `create_profile` in
   `place_rib_with_holes()`.
