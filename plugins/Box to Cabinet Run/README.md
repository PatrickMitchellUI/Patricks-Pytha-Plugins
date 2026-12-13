# Box to Cabinet Run

Divides a reference block into a run of individually-configurable
cabinets sitting on one continuous kicker and one continuous
benchtop. Rebuilds the functionality a broken prior tool was meant to
provide — pre-dividing a long block into correctly-sized sub-cabinets,
the piece PYTHA's own native "Cabinet from Box" function (which
converts one block into one cabinet at a time) doesn't cover on its
own.

## Authoring

Built with Claude (Anthropic), August 2026, for Patrick / joinery-ops.
Version 1.1. See the in-file header comment for the full design
history and changelog — this plugin directly reuses and extends the
Block to Standard Kicker (rib geometry, Type Automatic naming,
toe-kick setback), Block to Joinery Wall (the `set_element_history`
edit pattern), Cube to 6-Sided Box (panel jointing), the Pegboard
plugin (confirmed `create_group`/history calls), and the Staircase
sample plugin (confirmed dialog layout: columns, group boxes) — and
follows naming conventions from *Willy's Workshop Manual*.

## Install

Copy this folder into `PYTHA-Settings-Directory\plugins\`. Because
this plugin has an **Edit Extension**, `config.xml` must sit alongside
`main_file.lua` — it will not be auto-generated the way a
function-only plugin's would be.

## Use

1. Select a reference block (the full run length). A **fresh** run
   defaults to dividing the block *evenly* across the default cabinet
   count — not a fixed nominal width.
2. A dialog opens, organised into sections (group boxes):
   - **Run Setup** — Number of cabinets, Quick-set width, Overall
     height, Overall depth (height/depth default to the selected
     block's own size but are independently editable).
   - **Cabinet Widths** — one field per cabinet, up to 16, plus
     "Last cabinet takes space from Cab #" (the last cabinet has
     nothing to its right to cascade into).
   - **Fronts & Shelves** (foldable) — per-cabinet front type code
     (`N`/`L`/`R`/`D`/`W`) and shelf count.
   - **Kicker** (foldable) — enabled, height, setback (toe kick
     depth), front/back on + thickness. One continuous kicker, not
     per-cabinet, no holes.
   - **Materials** (foldable) — Carcass thickness, Door thickness,
     Benchtop thickness, Benchtop on/off.
3. To **edit** an existing run: re-select its group and invoke this
   plugin's edit action — it reopens with that run's own settings
   restored, not the last-used global defaults.

### Front type codes
`N` = none (open) · `L` = Door LH · `R` = Door RH · `D` = Double door
(splits into a Door LH + Door RH leaf) · `W` = Drawer

## Adding cabinets actually adds inputs now

PYTHA dialogs can't add or remove controls once open. Rather than
living with "changing the count doesn't add width fields," 16
width/front/shelf rows are pre-created up front and enabled/disabled
to match the current count — so increasing "Number of cabinets"
genuinely reveals more usable width fields in the same dialog session.

## Geometry — what's real vs. placeholder

**Real, fully tested geometry:**
- The kicker — identical math to the standalone Kicker plugin,
  spanning the full run length as ONE continuous piece, with an
  optional **setback** (toe kick depth) recessing the whole frame
  from the front — the back rail stays flush with the true depth.
  Ribs are placed automatically at every cabinet **junction** plus
  both ends — no manual rib count, no holes.
- The benchtop — one continuous slab across the full run, with a
  small overhang, sitting above the **overall height**.
- Each cabinet's carcass — End/End/Top/Bottom/Back, let in the same
  way as Cube to 6-Sided Box, sized to the **overall height/depth**
  (independent of the raw selected block once you override them).

**Placeholder geometry** (flagged in the code):
- Fronts (doors/drawers) are a single flat panel at the door
  thickness, sized to the opening and named per the manual's
  convention — not hinge-drilled yet.
- Shelves are flat panels at the count you specify — not drilled for
  adjustable shelf pins yet (all named "Fix Shelf" regardless).

## No-gap guarantee

Cabinet widths are stored as an array that's re-normalised after
every edit: any floating-point drift from cascading is folded into
the last cabinet, so the sum is always **exactly** the block length.
Tested directly — see `cascade_set_width()` in the source.

## Naming (Willy's Workshop Manual, p.6–9)

`End`, `Top`, `Bottom`, `Fix Shelf`, `Door LH`, `Door RH` — used
exactly as the manual recommends. Kicker parts reuse the Standard
Kicker plugin's own Type Automatic names (`Kicker_Front_Face`,
`Kicker_Internal_Web`, etc.) unchanged.

## Confirmed vs. still a guess

**Confirmed**: `create_group`/`set_element_name` and the group
teardown/history pattern (against Pegboard); the dialog's 4-column
layout, `group_box`/`foldable_group_box`, `text_spin`/`text_display`,
and correct radio-button column usage (against the Staircase sample
plugin's actual source — this also root-caused and fixed a real
layout bug in the previous version, not just patched around it).

**Still unconfirmed:** material assignment
(`pytha.set_element_material` with a plain string name) — confirmed
not reliably working as written, left in as a harmless no-op.

## Testing

Verified with a stubbed PYTHA environment (not a real PYTHA session):
- Geometry: cascade edits, last-cabinet source edits, junction rib
  counts across 1–8 cabinets, kicker setback, overall height/depth
  overrides — all collision-free, zero degenerate parts.
- Fresh-start even division on a new block (not a fixed 500mm).
- Dialog: runs end-to-end against a full control stub; confirms all
  group boxes balance, no stray radio buttons remain, and the 16
  pre-created cabinet rows correctly enable/disable to match count.
- Edit round-trip: build → history saved → loaded with every field
  restored exactly → cascading edit during "editing" → old group's
  members fully deleted → new group's history reflects the edit.
