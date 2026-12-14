-- Door Gap Wizard (v0.5.1)
-- ---------------------------------------------------------------------
-- Select a set of door / drawer-front panels and set the gap between
-- them. A panel with neighbours on both sides grows or shrinks EQUALLY
-- on both sides, so its midpoint never moves: the gap you type is
-- shared half-and-half by the two panels either side of it. Only an
-- END panel (an open edge with no neighbour) may shift, so that its
-- open edge can sit at the End reveal while its inner edge keeps the
-- joint gap.
--
-- WHAT IT DOES
--   * Pick the panels (multi-select). Thickness axis = the panel's
--     thinnest world axis. The other two are its "side-by-side" axis
--     (horizontal) and its "stacked" axis (vertical, or the second
--     horizontal for a panel lying flat).
--   * For each panel and each in-plane axis it finds the nearest
--     selected neighbour on each side (same plane, overlapping in the
--     other in-plane axis, within SEARCH_DIST). The neighbour gap as
--     DRAWN is the reference; the panel is resized so that gap becomes
--     the target. Each edge moves (target - drawn gap) / 2.
--   * An OPEN edge (no selected neighbour beyond it) is set at the
--     reveal for that axis ("Ends" or "Top / bottom") MEASURED FROM THE
--     CARCASS: the outer face of the part just behind the panel (end
--     panel for ends, top/bottom panel for top and bottom), found with
--     pytha.enumerate_parts. Reveal mode: Half the gap, Flush (0) or
--     Custom. Shop standard: 1.5 between, 1.5 at the carcass edges.
--     No carcass found behind an edge: measured from the drawn edge, and
--     the status line counts it.
--   * Negative change is fine: a smaller gap than drawn enlarges the
--     panels.
--
-- RE-RUNNING / EDIT
--   Each panel remembers its ORIGINAL (as drawn) box and the whole set
--   in element history (HISTORY_KEY). Gaps are always worked out from
--   the original boxes, so changing 3 -> 2 -> 4 never compounds.
--   Select any panel of a set and press Edit to reopen the whole set.
--   If a panel was resized by hand afterwards (its box no longer
--   matches what this plugin left), the plugin undoes its own last
--   edge moves on the new box and treats that as the new original, so
--   the hand edit is kept and the gaps stay right.
--
-- NOTES / assumptions (verify in PYTHA)
--  1) Resizing uses pytha.stretch_element(el, {lx,ly,lz},
--     {pivot={"mid","mid","mid"}}) with explicit world axes. Per the
--     wiki, stretch sets an absolute size and a 0 keeps that axis.
--     Stretch SCALES the part, which is exact for a rectangular door
--     but would distort existing machining (hinge cups, handle holes).
--     Run Type automatic / handles AFTER gapping.
--  2) get_element_bounding_box is asked for in world axes, so panels
--     must be square to the world (same limit as the other plugins).
--     The box includes reference points; a part with reference points
--     outside its geometry will mis-measure.
--  3) History is only written to a panel that has no history of its
--     own (or already has ours), so parts owned by another plugin or a
--     generator are never overwritten. Those panels still get gapped,
--     but Edit won't reopen the set from them, and they re-measure from
--     their current size next run.
--  4) Cancel does not roll back. Every change is applied live and its
--     history is written at the same moment, so the panels and their
--     history always agree. Use "Back to original" before Cancel, or
--     Ctrl+Z, if you don't want the result.
--  5) Lengths are stored in metres and converted to PYTHA's working
--     unit (pytha.get_length_unit), so a model in cm still works.
--  6) A Cabinet Run (or any plugin that rebuilds its doors on Edit)
--     recreates its doors, so gaps need re-applying after that edit.
-- ---------------------------------------------------------------------

local HISTORY_KEY  = "door_gaps_history"
local SETTINGS_KEY = "door_gaps_settings"
local PRESETS_KEY  = "door_gaps_presets"

-- Presets in millimetres. reveal: "half" | "flush" | number (custom).
-- Slot 1 is the shop standard; "Save as shop standard" overwrites it.
local DEFAULT_PRESETS = {
    { name = "Shop standard", side = 1.5, stack = 1.5, reveal = "equal" },
    { name = "Tight",         side = 2, stack = 2, reveal = "half" },
    { name = "Wide",          side = 4, stack = 4, reveal = "half" },
}

-- Defaults in millimetres (converted with mm_units()).
local DEFAULT_GAP_SIDE_MM  = 1.5   -- shop standard: 1.5 between,
local DEFAULT_GAP_STACK_MM = 1.5
local DEFAULT_REVEAL_MM    = 1.5   -- and 1.5 at the carcass edges
local CARCASS_DEPTH_MM     = 50    -- carcass must sit within this behind the panel
local CARCASS_COVER        = 0.5   -- and cover this share of the panel's other side
local CARCASS_WINDOW_MM    = 25    -- overlay: carcass outer face at most this far inside the panel edge
local DIM_OFFSET_MM        = 60    -- size overlay: distance of the lines from the panels
local SEARCH_DIST_MM       = 100   -- furthest a neighbour can be and still count
local OVERLAP_TOL_MM       = 2     -- neighbours may overlap this much (drawn slightly proud)
local MIN_SHARED_MM        = 5     -- shared length in the other in-plane axis to be a neighbour
local PLANE_TOL_MM         = 25    -- max distance apart in the thickness axis
local MIN_PANEL_MM         = 10    -- never shrink a panel below this
local MATCH_TOL_MM         = 0.05  -- "box unchanged since we last touched it"

local WORLD = { u_axis = "x", v_axis = "y", w_axis = "z" }

-- ---------------------------------------------------------------------
-- units
-- ---------------------------------------------------------------------
local function metres_per_unit()
    local ok, _, factor = pcall(pytha.get_length_unit)
    if ok and type(factor) == "number" and factor > 0 then return factor end
    return 0.001 -- assume mm
end

local function mm_units(v_mm) return v_mm / 1000 / metres_per_unit() end
local function units_to_m(v) return v * metres_per_unit() end
local function m_to_units(v) return v / metres_per_unit() end

-- ---------------------------------------------------------------------
-- small helpers
-- ---------------------------------------------------------------------
local function copy3(p) return { p[1], p[2], p[3] } end

local function box_of(el)
    local ok, bb = pcall(pytha.get_element_bounding_box, el, WORLD)
    if not ok or type(bb) ~= "table" or bb[1] == nil then return nil end
    return { min = copy3(bb[1]), max = copy3(bb[2]) }
end

local function boxes_match(a, b, tol)
    if a == nil or b == nil then return false end
    for i = 1, 3 do
        if math.abs(a.min[i] - b.min[i]) > tol or math.abs(a.max[i] - b.max[i]) > tol then return false end
    end
    return true
end

local function extent(b, i) return b.max[i] - b.min[i] end

-- Thickness axis = thinnest; returns side-by-side axis, stacked axis, thickness axis.
local function panel_axes(b)
    local t = 1
    for i = 2, 3 do if extent(b, i) < extent(b, t) then t = i end end
    if t == 3 then return 1, 2, 3 end          -- lying flat: x, then y
    local side = (t == 1) and 2 or 1           -- the other horizontal
    return side, 3, t
end

-- Distance between two 1D intervals (negative = they overlap by that much).
local function interval_gap(a0, a1, b0, b1)
    return math.max(a0, b0) - math.min(a1, b1)
end

local function shared_len(a0, a1, b0, b1)
    return math.min(a1, b1) - math.max(a0, b0)
end

-- Expand groups to their member parts, keep parts only, de-duplicate.
local function collect_parts(list)
    local out, seen = {}, {}
    local function add(el)
        if el == nil or seen[el] then return end
        seen[el] = true
        local ok, kind = pcall(pytha.get_element_type, el)
        if ok and kind == "group" then
            local ok2, members = pcall(pytha.get_group_members, el)
            if ok2 and members then for _, m in ipairs(members) do add(m) end end
        elseif not ok or kind == "part" then
            table.insert(out, el)
        end
    end
    for _, el in ipairs(list or {}) do add(el) end
    return out
end

-- ---------------------------------------------------------------------
-- history
-- ---------------------------------------------------------------------
local function read_history(el)
    local ok, h, id = pcall(pytha.get_element_history, el)
    if not ok then return nil, false end
    if h == nil then return nil, true end                 -- free to write
    if id == HISTORY_KEY or (type(h) == "table" and h.door_gaps == 1) then
        return h, true                                    -- ours
    end
    return nil, false                                     -- someone else's
end

local function settings_to_store(data)
    return {
        gap_side_m  = units_to_m(data.gap_side),
        gap_stack_m = units_to_m(data.gap_stack),
        reveal_mode = data.reveal_mode,
        show_dims   = data.show_dims,
        reveal_side_m  = units_to_m(data.reveal_side),
        reveal_stack_m = units_to_m(data.reveal_stack),
        do_side     = data.do_side,
        do_stack    = data.do_stack,
    }
end

local function settings_from_store(s, data)
    if type(s) ~= "table" then return end
    if s.gap_side_m  then data.gap_side  = m_to_units(s.gap_side_m)  end
    if s.gap_stack_m then data.gap_stack = m_to_units(s.gap_stack_m) end
    if s.show_dims ~= nil then data.show_dims = s.show_dims end
    if s.reveal_mode then data.reveal_mode = s.reveal_mode
    elseif s.reveal_half ~= nil then data.reveal_mode = s.reveal_half and "half" or "custom" end
    if s.reveal_side_m  then data.reveal_side  = m_to_units(s.reveal_side_m)  end
    if s.reveal_stack_m then data.reveal_stack = m_to_units(s.reveal_stack_m) end
    if s.do_side   ~= nil then data.do_side   = s.do_side   end
    if s.do_stack  ~= nil then data.do_stack  = s.do_stack  end
end

local function default_data()
    return {
        gap_side  = mm_units(DEFAULT_GAP_SIDE_MM),
        gap_stack = mm_units(DEFAULT_GAP_STACK_MM),
        reveal_mode  = "equal",
        show_dims    = true,
        reveal_side  = mm_units(DEFAULT_REVEAL_MM),
        reveal_stack = mm_units(DEFAULT_REVEAL_MM),
        do_side   = true,
        do_stack  = true,
    }
end

-- ---------------------------------------------------------------------
-- set up: original boxes and neighbour gaps (measured once)
-- ---------------------------------------------------------------------
-- panel = { el, base = box, axes = {side, stack, thick},
--           drawn_gap = { [axis] = {minus = g|nil, plus = g|nil} },
--           can_write = bool }
-- Carcass edges ------------------------------------------------------
-- An open edge's reveal is measured from the carcass, not from where the
-- panel was drawn. The carcass part for an edge is any part NOT in the
-- set that sits just behind the panel (touching or within
-- CARCASS_DEPTH_MM in the thickness axis, never in the panel's own
-- plane) and covers at least CARCASS_COVER of the panel along the other
-- in-plane axis (so end panels count for the ends and top/bottom panels
-- for top and bottom, but not each other). Its outermost face on that
-- side is the carcass edge. No such part: the drawn edge is used.
local function find_carcass(panels)
    local in_set = {}
    local env = nil
    for _, p in ipairs(panels) do
        in_set[p.el] = true
        if env == nil then env = { min = copy3(p.base.min), max = copy3(p.base.max) }
        else for i = 1, 3 do
            env.min[i] = math.min(env.min[i], p.base.min[i]); env.max[i] = math.max(env.max[i], p.base.max[i])
        end end
        p.carcass = {}
    end
    if env == nil then return end
    local pad = mm_units(200)
    local others = {}
    -- enumerate_parts returns a full generic-for triple (iterator, state,
    -- control), so it must be called in the for statement itself. Taking
    -- only its first value (e.g. through pcall) breaks with "bad argument
    -- #1 to 'for iterator'" (v0.4 bug, seen in V26).
    pcall(function()
        for part in pytha.enumerate_parts() do
            if not in_set[part] then
                local b = box_of(part)
                if b then
                    local near = true
                    for i = 1, 3 do
                        if b.max[i] < env.min[i] - pad or b.min[i] > env.max[i] + pad then near = false end
                    end
                    if near then table.insert(others, b) end
                end
            end
        end
    end)
    local depth = mm_units(CARCASS_DEPTH_MM)
    local tiny = mm_units(1)
    local reach = mm_units(SEARCH_DIST_MM)
    for _, p in ipairs(panels) do
        local t = p.axes[3]
        for k = 1, 2 do
            local a, b = p.axes[k], p.axes[3 - k]
            local need = (p.base.max[b] - p.base.min[b]) * CARCASS_COVER
            local window = mm_units(CARCASS_WINDOW_MM)
            local lo, hi           -- overlay: outer face of a part behind the panel
            local in_lo, in_hi     -- inset: inner face of a part beside it, in its plane
            for _, c in ipairs(others) do
                local t_overlap = shared_len(p.base.min[t], p.base.max[t], c.min[t], c.max[t])
                local t_gap = interval_gap(p.base.min[t], p.base.max[t], c.min[t], c.max[t])
                if shared_len(p.base.min[b], p.base.max[b], c.min[b], c.max[b]) >= need then
                    if t_overlap > tiny then
                        -- in the panel's own plane: an inset door's end panel, top, bottom
                        if c.max[a] <= p.base.min[a] + tiny and c.max[a] >= p.base.min[a] - reach then
                            in_lo = in_lo and math.max(in_lo, c.max[a]) or c.max[a]
                        end
                        if c.min[a] >= p.base.max[a] - tiny and c.min[a] <= p.base.max[a] + reach then
                            in_hi = in_hi and math.min(in_hi, c.min[a]) or c.min[a]
                        end
                    elseif t_gap <= depth then
                        -- behind the panel: overlay. Only parts whose outer face is
                        -- at the panel's edge (within `window` inside it, `reach`
                        -- outside), so a division further along never counts (v0.5 bug)
                        p.front = (c.min[t] >= p.base.max[t] - tiny) and "min" or "max"
                        if c.max[a] > p.base.min[a] + tiny and c.min[a] >= p.base.min[a] - reach
                            and c.min[a] <= p.base.min[a] + window then
                            lo = lo and math.min(lo, c.min[a]) or c.min[a]
                        end
                        if c.min[a] < p.base.max[a] - tiny and c.max[a] <= p.base.max[a] + reach
                            and c.max[a] >= p.base.max[a] - window then
                            hi = hi and math.max(hi, c.max[a]) or c.max[a]
                        end
                    end
                end
            end
            -- an inset frame beside the panel wins over parts behind it
            lo, hi = in_lo or lo, in_hi or hi
            p.carcass[a] = { lo = lo, hi = hi }
        end
    end
end

local function prepare(parts)
    local panels = {}
    local tol = mm_units(MATCH_TOL_MM)
    for _, el in ipairs(parts) do
        local now = box_of(el)
        if now then
            local h, can_write = read_history(el)
            local base = now
            if h and h.base_m and h.applied_m then
                local applied = { min = {}, max = {} }
                local stored  = { min = {}, max = {} }
                for i = 1, 3 do
                    applied.min[i] = m_to_units(h.applied_m.min[i]); applied.max[i] = m_to_units(h.applied_m.max[i])
                    stored.min[i]  = m_to_units(h.base_m.min[i]);    stored.max[i]  = m_to_units(h.base_m.max[i])
                end
                if boxes_match(now, applied, tol) then
                    base = stored
                else
                    -- Resized by hand since: rebuild its "as drawn" box by
                    -- undoing our last edge moves on its new box, so the set
                    -- stays measured from one reference (no double counting).
                    base = { min = {}, max = {} }
                    for i = 1, 3 do
                        base.min[i] = now.min[i] - (applied.min[i] - stored.min[i])
                        base.max[i] = now.max[i] + (stored.max[i] - applied.max[i])
                    end
                end
            end
            local s, v, t = panel_axes(base)
            table.insert(panels, { el = el, base = base, axes = { s, v, t }, can_write = can_write, history = h })
        end
    end

    local search  = mm_units(SEARCH_DIST_MM)
    local ovl     = mm_units(OVERLAP_TOL_MM)
    local shared  = mm_units(MIN_SHARED_MM)
    local planetl = mm_units(PLANE_TOL_MM)

    for _, p in ipairs(panels) do
        p.drawn_gap = {}
        local t = p.axes[3]
        for k = 1, 2 do
            local a = p.axes[k]
            local b = p.axes[3 - k]
            local best_minus, best_plus
            for _, q in ipairs(panels) do
                if q ~= p
                    and shared_len(p.base.min[b], p.base.max[b], q.base.min[b], q.base.max[b]) > shared
                    and interval_gap(p.base.min[t], p.base.max[t], q.base.min[t], q.base.max[t]) <= planetl then
                    local g_plus  = q.base.min[a] - p.base.max[a]
                    local g_minus = p.base.min[a] - q.base.max[a]
                    if g_plus >= -ovl and g_plus <= search and (best_plus == nil or g_plus < best_plus) then
                        best_plus = g_plus
                    end
                    if g_minus >= -ovl and g_minus <= search and (best_minus == nil or g_minus < best_minus) then
                        best_minus = g_minus
                    end
                end
            end
            p.drawn_gap[a] = { minus = best_minus, plus = best_plus }
        end
    end
    find_carcass(panels)
    return panels
end

-- ---------------------------------------------------------------------
-- the maths: target size for one panel (pure, no PYTHA calls)
-- ---------------------------------------------------------------------
-- Reveal actually used on an axis (half the gap, or the typed value).
local function reveal_for(data, which)
    if which == "side" then
        if data.reveal_mode == "half" then return data.gap_side / 2 end
        if data.reveal_mode == "equal" then return data.gap_side end
        if data.reveal_mode == "flush" then return 0 end
        return data.reveal_side
    end
    if data.reveal_mode == "half" then return data.gap_stack / 2 end
    if data.reveal_mode == "equal" then return data.gap_stack end
    if data.reveal_mode == "flush" then return 0 end
    return data.reveal_stack
end

-- Returns the new box {min, max} (thickness axis untouched) and flags.
-- Each edge moves inward by: (gap - drawn gap) / 2 at a joint, or the
-- reveal at an open edge. A panel with joints on both sides moves both
-- edges by the same amount (midpoint fixed; uneven drawn gaps averaged).
local function target_box(p, data)
    local nb = { min = copy3(p.base.min), max = copy3(p.base.max) }
    local flags = { uneven = false, clamped = false, shifted = false }
    local settings = {
        [p.axes[1]] = data.do_side  and { gap = data.gap_side,  reveal = reveal_for(data, "side")  },
        [p.axes[2]] = data.do_stack and { gap = data.gap_stack, reveal = reveal_for(data, "stack") },
    }
    for k = 1, 2 do
        local a = p.axes[k]
        local set = settings[a]
        if set then
            local g = p.drawn_gap[a]
            local move_lo, move_hi
            if g.minus and g.plus then
                local ref = (g.minus + g.plus) / 2
                if math.abs(g.minus - g.plus) > mm_units(0.1) then flags.uneven = true end
                move_lo = (set.gap - ref) / 2
                move_hi = move_lo
            else
                -- open edge: carcass edge + reveal (drawn edge if no carcass)
                local cc = p.carcass and p.carcass[a] or {}
                if g.minus then move_lo = (set.gap - g.minus) / 2
                else
                    move_lo = (cc.lo and (cc.lo - p.base.min[a]) or 0) + set.reveal
                    if not cc.lo then flags.no_carcass = (flags.no_carcass or 0) + 1 end
                end
                if g.plus then move_hi = (set.gap - g.plus) / 2
                else
                    move_hi = (cc.hi and (p.base.max[a] - cc.hi) or 0) + set.reveal
                    if not cc.hi then flags.no_carcass = (flags.no_carcass or 0) + 1 end
                end
            end
            if math.abs(move_lo - move_hi) > 1e-9 then flags.shifted = true end
            local lo = p.base.min[a] + move_lo
            local hi = p.base.max[a] - move_hi
            local floor = mm_units(MIN_PANEL_MM)
            if hi - lo < floor then
                local c = (lo + hi) / 2
                lo, hi = c - floor / 2, c + floor / 2
                flags.clamped = true
            end
            nb.min[a], nb.max[a] = lo, hi
        end
    end
    return nb, flags
end

-- ---------------------------------------------------------------------
-- apply (live) + write history
-- ---------------------------------------------------------------------
local function box_to_m(b)
    return { min = { units_to_m(b.min[1]), units_to_m(b.min[2]), units_to_m(b.min[3]) },
             max = { units_to_m(b.max[1]), units_to_m(b.max[2]), units_to_m(b.max[3]) } }
end

-- ---------------------------------------------------------------------
-- size overlay: dimension-style lines drawn over the model while the
-- dialog is open (pyux.highlight_line, V26). They are display-only, not
-- model elements, so nothing is ever left in the model; OK clears them.
-- (Real dimension elements, pydim.*, need PYTHA V27.)
-- ---------------------------------------------------------------------
local function len_text(v)
    local t = string.format("%.2f", units_to_m(v) * 1000):gsub("0+$", ""):gsub("%.$", "")
    return t
end

local function overlay_line(axis, from, to, level_axis, level, t_axis, t_val, label)
    if to - from <= 1e-9 then return end
    local c1, c2 = { 0, 0, 0 }, { 0, 0, 0 }
    c1[axis], c2[axis] = from, to
    c1[level_axis], c2[level_axis] = level, level
    c1[t_axis], c2[t_axis] = t_val, t_val
    pcall(pyux.highlight_line, c1, c2, { arrow = 2, text = label })
    return true
end

-- One chain along `a`: open-edge reveal, panel, gap, panel ... reveal.
local function draw_chain(list, a, level_axis, level, t, t_val)
    table.sort(list, function(x, y) return x.now.min[a] < y.now.min[a] end)
    local count = 0
    local first, last = list[1], list[#list]
    local cc = first.carcass and first.carcass[a] or {}
    if cc.lo and not first.drawn_gap[a].minus then
        if overlay_line(a, cc.lo, first.now.min[a], level_axis, level, t, t_val, len_text(first.now.min[a] - cc.lo)) then count = count + 1 end
    end
    for i, q in ipairs(list) do
        if overlay_line(a, q.now.min[a], q.now.max[a], level_axis, level, t, t_val, len_text(q.now.max[a] - q.now.min[a])) then count = count + 1 end
        local nxt = list[i + 1]
        if nxt then
            local g = nxt.now.min[a] - q.now.max[a]
            if g > 1e-9 and g <= mm_units(SEARCH_DIST_MM) then
                if overlay_line(a, q.now.max[a], nxt.now.min[a], level_axis, level, t, t_val, len_text(g)) then count = count + 1 end
            end
        end
    end
    cc = last.carcass and last.carcass[a] or {}
    if cc.hi and not last.drawn_gap[a].plus then
        if overlay_line(a, last.now.max[a], cc.hi, level_axis, level, t, t_val, len_text(cc.hi - last.now.max[a])) then count = count + 1 end
    end
    return count
end

local function draw_overlay(data)
    pcall(pyux.clear_highlights)
    data.overlay_lines = 0
    if not data.show_dims then return end
    local off = mm_units(DIM_OFFSET_MM)
    local near = mm_units(5)
    local plane_tol = mm_units(PLANE_TOL_MM)
    for _, p in ipairs(data.panels) do p.now = box_of(p.el) end

    -- clusters of panels in one plane with the same axes
    local planes = {}
    for _, p in ipairs(data.panels) do
        if p.now then
            local t = p.axes[3]
            local key = p.axes[1] .. p.axes[2] .. t
            local fv = (p.front == "max") and p.now.max[t] or p.now.min[t]
            local hit
            for _, pl in ipairs(planes) do
                if pl.key == key and math.abs(pl.t_val - fv) <= plane_tol then hit = pl; break end
            end
            if not hit then hit = { key = key, t_val = fv, list = {} }; table.insert(planes, hit) end
            table.insert(hit.list, p)
        end
    end

    for _, pl in ipairs(planes) do
        local a, b, t = pl.list[1].axes[1], pl.list[1].axes[2], pl.list[1].axes[3]
        -- side-by-side chain along the top of the run: panels whose top is
        -- the highest top (within 5 mm), i.e. doors plus top drawers
        if data.do_side then
            local top = -math.huge
            for _, p in ipairs(pl.list) do top = math.max(top, p.now.max[b]) end
            local row = {}
            for _, p in ipairs(pl.list) do if top - p.now.max[b] <= near then table.insert(row, p) end end
            data.overlay_lines = data.overlay_lines + draw_chain(row, a, b, top + off, t, pl.t_val)
        end
        -- stacked chains: columns of two or more panels (drawer banks), drawn
        -- just right of the column
        if data.do_stack then
            local used = {}
            for i, p in ipairs(pl.list) do
                if not used[i] then
                    local col = { p }
                    used[i] = true
                    for j = i + 1, #pl.list do
                        local q = pl.list[j]
                        if not used[j] then
                            local sh = shared_len(p.now.min[a], p.now.max[a], q.now.min[a], q.now.max[a])
                            if sh >= 0.5 * math.min(p.now.max[a] - p.now.min[a], q.now.max[a] - q.now.min[a]) then
                                table.insert(col, q); used[j] = true
                            end
                        end
                    end
                    if #col >= 2 then
                        local right = -math.huge
                        for _, q in ipairs(col) do right = math.max(right, q.now.max[a]) end
                        data.overlay_lines = data.overlay_lines + draw_chain(col, b, a, right + off / 2, t, pl.t_val)
                    end
                end
            end
        end
    end
end

local function apply_all(data)
    local stats = { panels = 0, side_pairs = 0, stack_pairs = 0, ends = 0, uneven = 0, clamped = 0, failed = 0, no_history = 0, no_carcass = 0 }
    local set = {}
    for _, p in ipairs(data.panels) do table.insert(set, p.el) end
    local store = settings_to_store(data)

    for _, p in ipairs(data.panels) do
        stats.panels = stats.panels + 1
        local nb, flags = target_box(p, data)
        local dims = { nb.max[1] - nb.min[1], nb.max[2] - nb.min[2], nb.max[3] - nb.min[3] }
        dims[p.axes[3]] = 0 -- 0 = keep thickness as is
        local ok = pcall(pytha.stretch_element, p.el, dims,
            { u_axis = "x", v_axis = "y", w_axis = "z", pivot = { "mid", "mid", "mid" } })
        if ok then
            -- End panels whose open-edge reveal differs from half a gap
            -- must shift: move the stretched box onto the target centre.
            local now = box_of(p.el)
            if now then
                local d, any = { 0, 0, 0 }, false
                for i = 1, 3 do
                    if i ~= p.axes[3] then
                        d[i] = (nb.min[i] + nb.max[i]) / 2 - (now.min[i] + now.max[i]) / 2
                        if math.abs(d[i]) > 1e-9 then any = true end
                    end
                end
                if any then ok = pcall(pytha.move_element, p.el, d) end
            end
        end
        if not ok then stats.failed = stats.failed + 1 end
        if flags.uneven then stats.uneven = stats.uneven + 1 end
        if flags.clamped then stats.clamped = stats.clamped + 1 end
        stats.no_carcass = stats.no_carcass + (flags.no_carcass or 0)

        local gs, gv = p.drawn_gap[p.axes[1]], p.drawn_gap[p.axes[2]]
        if gs.plus then stats.side_pairs = stats.side_pairs + 1 end
        if gv.plus then stats.stack_pairs = stats.stack_pairs + 1 end
        if not (gs.plus and gs.minus) then stats.ends = stats.ends + 1 end

        if p.can_write then
            local applied = box_of(p.el) or p.base
            pcall(pytha.set_element_history, p.el, {
                door_gaps = 1,
                base_m = box_to_m(p.base),
                applied_m = box_to_m(applied),
                set = set,
                settings = store,
            }, HISTORY_KEY)
        else
            stats.no_history = stats.no_history + 1
        end
    end
    pcall(pyio.save_values, SETTINGS_KEY, store)
    data.stats = stats
    draw_overlay(data)
    return stats
end

local function status_text(s)
    if s == nil then return "" end
    local t = string.format("%d panels, %d side-by-side joints, %d stacked joints", s.panels, s.side_pairs, s.stack_pairs)
    local warn = {}
    if s.uneven > 0 then table.insert(warn, s.uneven .. " drawn uneven (averaged)") end
    if s.clamped > 0 then table.insert(warn, s.clamped .. " hit minimum size") end
    if s.failed > 0 then table.insert(warn, s.failed .. " could not be resized") end
    if s.no_history > 0 then table.insert(warn, s.no_history .. " owned by another tool (no Edit)") end
    if s.no_carcass > 0 then table.insert(warn, s.no_carcass .. " open edges have no carcass behind (reveal from drawn edge)") end
    if #warn > 0 then t = t .. ". " .. table.concat(warn, ", ") end
    return t
end

-- ---------------------------------------------------------------------
-- dialog
-- ---------------------------------------------------------------------
-- presets ------------------------------------------------------------
local function load_presets()
    local stored = pyio.load_values(PRESETS_KEY)
    local list = {}
    for i, d in ipairs(DEFAULT_PRESETS) do
        local p = { name = d.name, side = d.side, stack = d.stack, reveal = d.reveal }
        local st = type(stored) == "table" and stored[i] or nil
        if type(st) == "table" and st.side and st.stack then
            p.side, p.stack, p.reveal = st.side, st.stack, st.reveal or "half"
        end
        list[i] = p
    end
    return list
end

-- Preset labels are always in mm, trailing zeros dropped: 3, 1.5, 2.25.
local function fmt_mm(v)
    local t = string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")
    return t
end

local function preset_text(p)
    local gap = (p.side == p.stack) and fmt_mm(p.side) or (fmt_mm(p.side) .. " / " .. fmt_mm(p.stack))
    local rev
    if p.reveal == "half" then rev = fmt_mm(p.side / 2) .. " reveal"
    elseif p.reveal == "equal" then rev = fmt_mm(p.side) .. " reveal"
    elseif p.reveal == "flush" then rev = "flush ends"
    else rev = fmt_mm(p.reveal) .. " reveal" end
    return p.name .. ": " .. gap .. " gap, " .. rev
end

local function to_mm(v) return units_to_m(v) * 1000 end
local function same_len(a, b) return math.abs(a - b) < 1e-6 end

-- Reveal (mm) a preset gives for a gap (mm).
local function preset_reveal(p, gap)
    if p.reveal == "half" then return gap / 2 end
    if p.reveal == "equal" then return gap end
    if p.reveal == "flush" then return 0 end
    return p.reveal
end

-- Which preset matches the values in effect (nil = Custom). Compared on the
-- resulting gaps and reveals, so 1.5 / Equal and 1.5 / Custom 1.5 both match.
local function matching_preset(data, presets)
    local gs, gt = to_mm(data.gap_side), to_mm(data.gap_stack)
    local rs, rt = to_mm(reveal_for(data, "side")), to_mm(reveal_for(data, "stack"))
    for i, p in ipairs(presets) do
        if same_len(gs, p.side) and same_len(gt, p.stack)
            and same_len(rs, preset_reveal(p, p.side)) and same_len(rt, preset_reveal(p, p.stack)) then
            return i
        end
    end
    return nil
end

local REVEAL_NOTES = {
    half   = "Ends and top/bottom get half the gap, measured from the carcass.",
    equal  = "Ends and top/bottom get the same as the gap, measured from the carcass.",
    flush  = "Open edges flush with the carcass (0 reveal).",
    custom = "Reveals measured from the carcass edge behind each end panel.",
}

-- dialog -------------------------------------------------------------
function door_gaps_dialog(dialog, data)
    dialog:set_window_title(pyloc "Door Gap Wizard")
    local presets = load_presets()

    dialog:create_label(1, pyloc "Preset")
    local preset_list = dialog:create_drop_list({ 2, 4 })

    dialog:create_group_box({ 1, 4 }, pyloc "Gaps")
    dialog:create_label(1, pyloc "Side by side")
    local side_box = dialog:create_text_box(2, pyui.format_length(data.gap_side))
    dialog:create_label(3, pyloc "Stacked")
    local stack_box = dialog:create_text_box(4, pyui.format_length(data.gap_stack))
    dialog:end_group_box()

    dialog:create_group_box({ 1, 4 }, pyloc "Open edges (ends, top, bottom)")
    local rb_half   = dialog:create_radio_button(1, pyloc "Half the gap")
    local rb_equal  = dialog:create_linked_radio_button(2, pyloc "Equal")
    local rb_flush  = dialog:create_linked_radio_button(3, pyloc "Flush")
    local rb_custom = dialog:create_linked_radio_button(4, pyloc "Custom")
    dialog:create_label(1, pyloc "Ends")
    local rev_side_box = dialog:create_text_box(2, "")
    dialog:create_label(3, pyloc "Top / bottom")
    local rev_stack_box = dialog:create_text_box(4, "")
    local note = dialog:create_label({ 1, 4 }, "")
    dialog:end_group_box()

    local more = dialog:create_foldable_group_box({ 1, 4 }, pyloc "More")
    local do_side_chk  = dialog:create_check_box({ 1, 2 }, pyloc "Side-by-side gaps")
    local do_stack_chk = dialog:create_check_box({ 3, 4 }, pyloc "Stacked gaps")
    local dims_chk = dialog:create_check_box({ 1, 4 }, pyloc "Show sizes in the model while editing")
    local save_btn = dialog:create_button({ 1, 2 }, pyloc "Save as shop standard")
    dialog:end_group_box()

    local status = dialog:create_text_display({ 1, 4 }, status_text(data.stats))

    local reset_btn = dialog:create_button({ 1, 2 }, pyloc "Back to original")
    dialog:create_ok_button(3)
    dialog:create_cancel_button(4)

    -- initial state
    do_side_chk:set_control_checked(data.do_side)
    do_stack_chk:set_control_checked(data.do_stack)
    dims_chk:set_control_checked(data.show_dims)
    local function sync_radios()
        rb_half:set_control_checked(data.reveal_mode == "half")
        rb_equal:set_control_checked(data.reveal_mode == "equal")
        rb_flush:set_control_checked(data.reveal_mode == "flush")
        rb_custom:set_control_checked(data.reveal_mode == "custom")
    end
    sync_radios()

    local function fill_presets()
        -- clear_control_items is the current name; reset_content the older one
        if not pcall(function() preset_list:clear_control_items() end) then
            pcall(function() preset_list:reset_content() end)
        end
        for _, p in ipairs(presets) do preset_list:insert_control_item(preset_text(p)) end
        preset_list:insert_control_item(pyloc "Custom")
    end

    local function sync_preset()
        local i = matching_preset(data, presets)
        preset_list:set_control_selection(i or (#presets + 1))
    end

    local function sync_reveals()
        rev_side_box:set_control_text(pyui.format_length(reveal_for(data, "side")))
        rev_stack_box:set_control_text(pyui.format_length(reveal_for(data, "stack")))
        if data.reveal_mode == "custom" then
            rev_side_box:enable_control(); rev_stack_box:enable_control()
        else
            rev_side_box:disable_control(); rev_stack_box:disable_control()
        end
        note:set_control_text(REVEAL_NOTES[data.reveal_mode] or "")
    end

    local function refresh()
        apply_all(data)
        sync_reveals()
        sync_preset()
        status:set_control_text(status_text(data.stats))
    end

    fill_presets()
    sync_preset()
    sync_reveals()

    -- preset picked: set gaps and reveal from it
    preset_list:set_on_change_handler(function(text, index)
        local p = presets[index]
        if p == nil then return end -- "Custom": keep current values
        data.gap_side, data.gap_stack = mm_units(p.side), mm_units(p.stack)
        if type(p.reveal) == "number" then
            data.reveal_mode = "custom"
            data.reveal_side, data.reveal_stack = mm_units(p.reveal), mm_units(p.reveal)
        else
            data.reveal_mode = p.reveal
        end
        side_box:set_control_text(pyui.format_length(data.gap_side))
        stack_box:set_control_text(pyui.format_length(data.gap_stack))
        sync_radios()
        refresh()
    end)

    -- typing a value: apply; the preset list then shows Custom unless it matches one
    local function length_handler(field)
        return function(text)
            local v = pyui.parse_length(text)
            if v ~= nil and v >= 0 then
                data[field] = v
                refresh()
            end
        end
    end
    side_box:set_on_change_handler(length_handler("gap_side"))
    stack_box:set_on_change_handler(length_handler("gap_stack"))
    rev_side_box:set_on_change_handler(length_handler("reveal_side"))
    rev_stack_box:set_on_change_handler(length_handler("reveal_stack"))

    local function set_mode(mode)
        return function(state)
            if state == false then return end
            if mode == "custom" and data.reveal_mode ~= "custom" then
                -- start the custom values from what is showing now
                data.reveal_side  = reveal_for(data, "side")
                data.reveal_stack = reveal_for(data, "stack")
            end
            data.reveal_mode = mode
            refresh()
        end
    end
    rb_half:set_on_click_handler(set_mode("half"))
    rb_equal:set_on_click_handler(set_mode("equal"))
    rb_flush:set_on_click_handler(set_mode("flush"))
    rb_custom:set_on_click_handler(set_mode("custom"))

    do_side_chk:set_on_click_handler(function(state) data.do_side = state; refresh() end)
    do_stack_chk:set_on_click_handler(function(state) data.do_stack = state; refresh() end)
    dims_chk:set_on_click_handler(function(state) data.show_dims = state; refresh() end)

    save_btn:set_on_click_handler(function()
        local p = presets[1]
        p.side, p.stack = to_mm(data.gap_side), to_mm(data.gap_stack)
        if data.reveal_mode == "custom" then
            p.reveal = to_mm(data.reveal_side) -- one reveal for ends and top/bottom
        else
            p.reveal = data.reveal_mode
        end
        local out = {}
        for i, q in ipairs(presets) do out[i] = { side = q.side, stack = q.stack, reveal = q.reveal } end
        pcall(pyio.save_values, PRESETS_KEY, out)
        fill_presets()
        sync_preset()
    end)

    reset_btn:set_on_click_handler(function()
        data.do_side, data.do_stack = false, false
        do_side_chk:set_control_checked(false)
        do_stack_chk:set_control_checked(false)
        more:set_control_checked(true) -- unfold so the unticked boxes are visible
        refresh()
    end)
end

-- ---------------------------------------------------------------------
-- entry points
-- ---------------------------------------------------------------------
local function run(parts, seed_settings)
    parts = collect_parts(parts)
    if #parts == 0 then
        pyui.alert(pyloc "No panels selected.")
        return
    end
    local data = default_data()
    settings_from_store(pyio.load_values(SETTINGS_KEY), data)
    settings_from_store(seed_settings, data)
    data.panels = prepare(parts)
    if #data.panels == 0 then
        pyui.alert(pyloc "None of the selected parts could be measured.")
        return
    end
    apply_all(data)
    pyui.run_modal_dialog(door_gaps_dialog, data)
    -- OK: remove the size overlay. (Cancel ends the plugin without running
    -- code; any highlight left is display-only and never part of the model.)
    pcall(pyux.clear_highlights)
end

function main()
    local parts = pyux.select_part(true, pyloc "Select the doors / drawer fronts to gap")
    if parts == nil then return end
    -- If the pick includes panels from an earlier set, keep their settings.
    local seed
    for _, el in ipairs(parts) do
        local h = read_history(el)
        if h and h.settings then seed = h.settings; break end
    end
    run(parts, seed)
end

function edit_door_gaps(element)
    local h = read_history(element)
    if h == nil or type(h.set) ~= "table" then
        pyui.alert(pyloc "This panel has no door-gap settings.")
        return
    end
    -- Drop handles to panels that no longer exist.
    local alive = {}
    for _, el in ipairs(h.set) do
        if box_of(el) then table.insert(alive, el) end
    end
    run(alive, h.settings)
end

-- exposed for tests only
DOOR_GAPS_TEST = { prepare = prepare, target_box = target_box, panel_axes = panel_axes, preset_text = preset_text,
                   default_data = default_data, status_text = status_text }
