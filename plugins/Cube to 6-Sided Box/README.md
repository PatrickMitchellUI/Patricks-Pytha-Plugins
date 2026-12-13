# Cube to 6-Sided Box

Selects a reference cube/block and rebuilds it as a six-panel carcass
(Bottom, Top, Left, Right, Back, Front) at a chosen material
thickness — a standard butt-jointed box.

## Install

Copy this folder into `PYTHA-Settings-Directory\plugins\` (find that
path from PYTHA-Central). It should appear as `Cube to 6-Sided Box`
in the generators menu.

## Use

1. Select a reference cube.
2. Click a point on its **front** face — this decides the layout.
   Top/Bottom is always the horizontal (Z) pair; whichever of X or Y
   your click lands closer to becomes Front/Back, and the remaining
   horizontal axis becomes Left/Right.
3. A live-preview dialog opens with:
   - **Panel thickness**
   - Three independent checkboxes — **Top/Bottom**, **Left/Right**,
     **Front/Back** — each meaning "this pair spans the full outer
     size."

## Joint order

Each pair has its own "spans full outer size" checkbox. Checked pairs
outrank unchecked ones; whichever pair outranks another gets let in
(inset by the thickness) against it. Ties within the checked group,
and within the unchecked group, break by a fixed priority: Top/Bottom,
then Left/Right, then Front/Back.

This is a genuine **sort**, not three independent yes/no flags, so it
can never produce a contradictory order (e.g. "A outranks B outranks
C outranks A"). Examples:

- **Top/Bottom checked only** (default) — the classic "ends over"
  carcass: Top/Bottom full, Left/Right and Front/Back let in.
- **Top/Bottom + Front/Back checked, Left/Right unchecked** —
  Top/Bottom full, Front/Back full width (let in only where Top/Bottom
  reaches), Left/Right let in against both.

The one order this can't reach directly is Front/Back > Left/Right >
Top/Bottom (all three checked but you specifically need that exact
ranking) — say so if you need it and a direct ranking control can be
added.

Checkbox states and thickness are remembered between runs.

## Grouping

All six panels are grouped via `pytha.create_group(data.panels)`,
named `Box <L>x<W>x<H>` (outer dimensions, rounded to the nearest
whole mm). Confirmed against the Pegboard plugin's own
`recreate_geometry()` — `create_group` / `set_element_name` are called
directly, and the group is torn down on rebuild via
`pytha.delete_element(pytha.get_group_members(data.group))`, matching
Pegboard exactly rather than deleting the group element itself.

## Notes / assumptions worth checking

1. `pytha.get_element_bounding_box()` returns a world-aligned box, so
   this assumes the reference cube isn't rotated relative to the world
   axes, and that it's sitting upright (Top/Bottom = Z).
2. `pyui.run_modal_dialog()` does **not** return true/false for
   OK/Cancel (confirmed against PYTHA's own Staircase sample). The
   live preview *is* the result — the cube is deleted once, up front,
   and panels rebuild as you edit fields. Cancel/undo in PYTHA
   (Ctrl+Z) the normal way if you don't want the result.
3. Material carry-over (`get_element_material` / `set_element_material`)
   is wrapped in `pcall` — a signature mismatch there won't crash the
   plugin, but check it actually carries over.
4. The front-face pick uses `pyux.select_coordinate` (confirmed) rather
   than `pyux.identify_face`, since that function's exact return shape
   wasn't confirmed. Worth switching later if you want picking to be
   more forgiving about exactly where on the face you click.
