# Block to Standard Kicker

Selects a reference block (Length × Depth × Height) and rebuilds it as
a standard toe-kick frame: a front face/structural assembly, a back
rail, and L-shaped end and internal ribs, out of a fixed material
thickness with one adjustable exception (the front face).

## Install

Copy this folder into `PYTHA-Settings-Directory\plugins\`. Should
appear as `Block to Standard Kicker` in the generators menu.

## Use

1. Select a reference block.
2. Click a point on its **front** (toe-kick) face.
3. A live-preview dialog opens with:
   - **Number of rails** — count of internal cross ribs (0 = bare
     frame; the four perimeter members always build regardless).
   - **Toe kick depth** — how far the *whole* frame sits back from the
     block's front face, leaving a recessed toe space the full width.
   - **Front face thickness** — the adjustable front layer only;
     everything else is fixed at 16.5mm.

## Geometry

- **Front Face** + **Front Structural** — two stacked layers spanning
  the full length: the adjustable-thickness face at the very front,
  a fixed 16.5mm structural layer immediately behind it.
- **Back Rail** — also spans the full length, matching the front (not
  let in between the ends).
- **Left End / Right End** — L-shaped: a vertical web (10mm short of
  the floor, flush with the top) plus a 90mm foot at the top, feet
  pointing **inward** toward the frame's centre.
- **N internal ribs** — same L-profile, feet all pointing the same
  direction, evenly spaced (including both ends) between the front
  structural layer and the back rail.

This was reverse-engineered from a supplied `Standard_Kicker.pdf` with
no readable dimensions, refined over several rounds of correction —
see the in-file NOTES for the full reasoning trail on each geometric
choice (toe kick recessing the whole frame, the two-layer front, foot
direction, etc.).

## Type Automatic naming

Every part gets a fixed **type name**, not a per-part label — parts
sharing a name are always geometrically identical (e.g. every internal
rib's web shares one name regardless of rail count). Names follow the
`End_LH` / `End_RH` convention seen in PYTHA's own shipped pattern
library. A companion pattern file (`Kicker_TypeAutomatic_Patterns.txt`,
not included in this folder — see project history) defines the actual
drilling connections between these named parts.

## Grouping

All rails are grouped via `pytha.create_group(data.rails)`, named
`Kicker <L>L` (the block's actual length, rounded to the nearest whole
mm — e.g. `Kicker 2400L`). Confirmed against the Pegboard plugin's own
`recreate_geometry()` — `create_group` / `set_element_name` are called
directly, and the group is torn down on rebuild via
`pytha.delete_element(pytha.get_group_members(data.group))`.

## Notes / assumptions worth checking

1. `get_element_bounding_box()` assumes a world-aligned, upright block
   (Z = height).
2. `pyui.run_modal_dialog()` does not return true/false — the live
   preview is the result; Cancel/undo via PYTHA's own Ctrl+Z.
3. Material assignment (`DEFAULT_MATERIAL = "White_PB_1"`) is
   **confirmed not working as currently written** — left in as a
   harmless no-op via `pcall`; worth fixing the actual call later.
4. Foot direction on internal ribs is a fixed guess (toward the Right
   End) since no side was specified — flag it if backwards.
5. The source drawing had no legible dimensions, so defaults (toe kick
   depth, foot width, bottom gap) are best-effort reconstructions, not
   measured values — worth confirming against the real standard before
   production use.
