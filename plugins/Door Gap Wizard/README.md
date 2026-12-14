# Door Gap Wizard (v0.5.1)

Sets the gap between door and drawer-front panels, and the reveal at the open
edges. A panel with neighbours on both sides grows or shrinks **equally on
both sides**, so its midpoint never moves. Only end panels may shift, and only
when the end reveal isn't half the gap.

## Use

1. Run **Door Gap Wizard** and select the fronts (multi-select; groups are
   opened up to their parts).
2. The dialog applies live:
   - **Preset**: Shop standard (1.5 between, reveals equal to the gap; the
     default), Tight (2 / 1), Wide (4 / 2), or Custom. The list shows whichever preset matches the current
     values; typing anything else shows Custom.
   - **Gaps**: Side by side and Stacked.
   - **Open edges (ends, top, bottom)**: an edge with no selected panel
     beyond it is set at the reveal **measured from the carcass**: the outer
     face of the part just behind it (the end panel for ends, the top or
     bottom panel for top and bottom). The plugin finds it by scanning the
     model (`pytha.enumerate_parts`), so the carcass doesn't need selecting.
     - **Half the gap**, **Equal** (same as the gap), **Flush** (0) or
       **Custom** (type Ends and Top / bottom).
     - No carcass behind an edge (a loose panel): the reveal is measured
       from where the panel was drawn, and the status line counts it.
   - **Sizes in the model**: while the dialog is open, dimension-style lines
     show every reveal, panel size and gap along the top of the run, and up the
     side of any drawer bank, and update live. They're display-only (not
     model elements), and OK removes them. Turn them off under More.
   - **More** (folded): which directions to adjust, **Show sizes in the model
     while editing**, and **Save as shop standard**, which stores the current values as preset 1 for next time
     (a custom reveal is saved as one value for ends and top/bottom).
   - **Back to original** puts every panel back to its drawn size.
3. OK. To change it later, select any one of the panels and press **Edit**.
   The whole set reopens with its own values.

Panels drawn touching, drawn with a gap, or drawn overlapping (up to 2 mm) all
work: the plugin measures the drawn gap and moves each edge by
`(target − drawn) / 2`. A smaller target than drawn enlarges the panels.

## How the carcass is found

For each open edge (no selected panel beyond it) the plugin looks for the
carcass part that edge should be measured from. It doesn't need selecting.

- **Inset doors** (in line with the carcass): an unselected part in the
  panel's own plane, right beside the edge, such as the end panel, top or
  bottom. The reveal is measured from its **inner** face.
- **Overlay doors** (in front of the carcass): an unselected part just behind
  the panel (touching, or up to 50 mm back) whose outer face is at the edge:
  no more than 25 mm inside it. The reveal is measured from that **outer**
  face. A division further along the door never counts.
- In both cases the part must cover at least half the panel along the other
  direction, so end panels set the ends and top/bottom panels set the top
  and bottom.
- Nothing found (a loose panel): the reveal is measured from the drawn edge,
  and the status line counts it.

## How neighbours are found

- Thickness axis = the panel's thinnest axis. A panel lying flat uses X/Y.
- A neighbour must be selected, be within 100 mm, share at least 5 mm along
  the other in-plane axis, and be within 25 mm in the thickness axis (same
  plane). So a carcass end or a panel behind is never a neighbour, even if
  selected.
- A panel between two different gaps (say 2 and 4) can't make both right
  without moving its midpoint. It uses the average and the status line says
  "drawn uneven".

## Re-running and hand edits

Each panel stores its drawn box, the size this plugin left it at, and the
whole set (`door_gaps_history`). Gaps are always worked out from the drawn
boxes, so 3 → 2 → 4 never compounds. If you resize a panel by hand
afterwards, the plugin undoes its own last edge moves on the new size and keeps
your edit.

## Check in PYTHA

1. **Confirmed in V26 (2026-12-14):** `stretch_element` with the mid pivot on
   a 6-door run (1.5 joints, 0.75 ends) and **Edit** reopening the set.
   Not yet run: custom end reveals, which add `pytha.move_element` (wiki
   signature `move_element(el, {dx,dy,dz})`), stacked gaps, and the v0.3
   drop list (`clear_control_items`, falling back to `reset_content`),
   radio buttons and foldable More.
2. Stretch **scales** the part. That's exact for a plain rectangular door, but
   would distort existing hinge cups or handle holes. Gap first, then run Type
   automatic and handles.
3. History is only written to panels with no history of their own, so a part
   owned by another plugin or generator is still gapped but won't reopen with
   Edit (the status line counts these). Does PYTHA's native Cabinet generator
   put Lua-visible history on its doors? Unknown.
4. **Cancel doesn't roll back**: changes are live. Use Back to original first,
   or Ctrl+Z.
5. Panels must be square to the world axes (world-aligned bounding box), the
   same limit as the other plugins.
6. Box to Cabinet Run rebuilds its doors on Edit, so re-apply gaps after
   editing a run.

## Test

```
lua5.3 tests/check_door_gaps.lua     # from the repo root; 81 checks
```

## Not possible on V26

- **Real dimension elements** (`pydim.*`) need V27, so the size overlay uses
  `pyux.highlight_line` lines with text instead.
- **"OK and run Type automatic":** the V26 Lua API has no call for Type
  automatic. Its workshop functions cover CAM drilling and grooves, dados and
  edge banding only. V27 adds `pytha.run_action` (runs the configured Quick
  Action), which might allow it if Quick Action can be set to Type automatic.
