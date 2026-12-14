-- Door Gap Wizard smoke test. Run from joinery-plugins/:
--   lua5.3 tests/check_door_gaps.lua
-- Adds a fake stretch_element (absolute size about the box midpoint, 0 keeps
-- an axis) and fake history ids on top of tests/pytha_stub.lua.
local S = dofile("tests/pytha_stub.lua")

local hist = {}        -- el -> {data, id}
pytha.get_length_unit = function() return "mm", 0.001 end
pytha.get_element_type = function(e) return e.kind == "group" and "group" or "part" end
pytha.get_element_bounding_box = function(e)
    if e.dead then error("no element") end
    return { { e.bbox[1][1], e.bbox[1][2], e.bbox[1][3] }, { e.bbox[2][1], e.bbox[2][2], e.bbox[2][3] } }
end
pytha.set_element_history = function(e, d, id) hist[e] = { d, id } end
pytha.get_element_history = function(e) local h = hist[e]; if h then return h[1], h[2] end end
pytha.stretch_element = function(e, dims, opt)
    assert(opt.pivot[1] == "mid" and opt.pivot[2] == "mid" and opt.pivot[3] == "mid", "pivot must be mid")
    for i = 1, 3 do
        if dims[i] ~= 0 then
            local mid = (e.bbox[1][i] + e.bbox[2][i]) / 2
            e.bbox[1][i] = mid - dims[i] / 2
            e.bbox[2][i] = mid + dims[i] / 2
        end
    end
end
local ctrls = {}
local hl, hl_last = {}, {}    -- size overlay (pyux.highlight_line)
pyux.highlight_line = function(c1, c2, opt) table.insert(hl, { c1 = c1, c2 = c2, text = opt and opt.text }) end
pyux.clear_highlights = function() if #hl > 0 then hl_last = hl end; hl = {} end
local scene = {}   -- carcass parts visible to enumerate_parts (doors added per run)
pytha.enumerate_parts = function()
    local list = {}
    for _, e in ipairs(scene) do list[#list + 1] = e end
    for _, e in ipairs(S.next_selection or {}) do list[#list + 1] = e end
    -- like PYTHA's: a generic-for triple whose iterator needs its numeric
    -- state, so code that keeps only the first value fails as in V26
    local i = 0
    local function step(st, prev)
        if type(st) ~= "number" then error("bad argument #1 to 'for iterator' (number expected, got " .. type(st) .. ")") end
        i = i + 1; return list[i]
    end
    return step, 0, nil
end
pytha.move_element = function(e, d)
    for i = 1, 3 do e.bbox[1][i] = e.bbox[1][i] + d[i]; e.bbox[2][i] = e.bbox[2][i] + d[i] end
end
pyui.run_modal_dialog = function(fn, d2)
    S.last_data = d2
    ctrls = {}
    local dlg = S.mock_dialog()
    local mt = getmetatable(dlg)
    local idx = mt.__index
    mt.__index = function(t, k)
        local f = idx(t, k)
        return function(self, col, text)
            local c = f(self, col, text)
            c.items = c.items or {}
            function c:insert_control_item(t) table.insert(self.items, t) end
            function c:clear_control_items() self.items = {} end
            function c:set_control_selection(i) self.selection = i end
            table.insert(ctrls, { kind = k, col = col, text = text, c = c })
            return c
        end
    end
    fn(dlg, d2)
end
local function ctrl(kind, n)
    local i = 0
    for _, c in ipairs(ctrls) do if c.kind == kind then i = i + 1; if i == n then return c.c end end end
end
local function type_side(v) ctrl("create_text_box", 1).on_change(tostring(v)) end

dofile("plugins/Door Gap Wizard/main_file.lua")

local fails, checks = 0, 0
local function near(a, b) return math.abs(a - b) < 1e-6 end
local function check(cond, msg)
    checks = checks + 1
    if not cond then fails = fails + 1; print("FAIL: " .. msg) end
end
-- panel: x0..x1 along X, thickness in Y (front 0..18), z0..z1
local function door(x0, x1, z0, z1, y0, y1)
    return { kind = "block", bbox = { { x0, y0 or 0, z0 }, { x1, y1 or 18, z1 } } }
end
local function mid(e, i) return (e.bbox[1][i] + e.bbox[2][i]) / 2 end
local function w(e, i) return e.bbox[2][i] - e.bbox[1][i] end
local function run(sel, settings)
    S.store["door_gaps_settings"] = settings
    S.next_selection = sel
    main()
    return S.last_data
end
-- reveal nil = "half the gap"; "flush"; a number = custom reveal for ends and top/bottom
local function gap_settings(side, stack, reveal)
    local mode = reveal == nil and "half" or (reveal == "flush" and "flush" or "custom")
    if reveal == "flush" then reveal = 0 end
    return { gap_side_m = side / 1000, gap_stack_m = stack / 1000,
             reveal_mode = mode,
             reveal_side_m = (reveal or 0) / 1000, reveal_stack_m = (reveal or 0) / 1000,
             do_side = true, do_stack = true }
end

-- 1) two doors drawn touching, 3 mm gap
local a, b = door(0, 600, 100, 820), door(600, 1200, 100, 820)
run({ a, b }, gap_settings(3, 3))
check(near(w(a, 1), 597) and near(w(b, 1), 597), "1 widths 597")
check(near(mid(a, 1), 300) and near(mid(b, 1), 900), "1 midpoints fixed")
check(near(b.bbox[1][1] - a.bbox[2][1], 3), "1 gap between = 3")
check(near(a.bbox[1][1], 1.5), "1 outer reveal = 1.5")
check(near(w(a, 3), 717), "1 lone height loses a gap (half each edge)")
check(near(w(a, 2), 18), "1 thickness untouched")

-- 2) re-run, reopens at this set's 3 mm; type 2: measured from original, no compounding
run({ a, b }, gap_settings(9, 9))
check(near(S.last_data.gap_side, 3), "2 re-select reopens with the set's own gap")
type_side(2)
check(near(w(a, 1), 598), "2 width 598 from original, not 595")
check(near(b.bbox[1][1] - a.bbox[2][1], 2), "2 gap = 2")

-- 3) bigger gap than drawn -> negative works the other way (enlarge)
local c, d = door(0, 600, 0, 700), door(605, 1205, 0, 700)
run({ c, d }, gap_settings(2, 0, 0))
check(near(d.bbox[1][1] - c.bbox[2][1], 2), "3 5mm drawn -> 2mm, panels grew")
check(near(w(c, 1), 601.5), "3 end door grew 1.5 at the joint only (outer edge reveal 0)")
check(near(w(c, 3), 700), "3 reveal 0 leaves open edges where drawn")
check(near(c.bbox[1][1], 0) and near(d.bbox[2][1], 1205), "3 reveal 0: outer side edges unmoved")

-- 3b) custom end reveal: 2 doors, 3 mm joint, 2 mm ends
local r1, r2 = door(0, 600, 0, 700), door(600, 1200, 0, 700)
run({ r1, r2 }, gap_settings(3, 3, 2))
check(near(r1.bbox[1][1], 2) and near(r2.bbox[2][1], 1198), "3b ends at 2 mm reveal")
check(near(r2.bbox[1][1] - r1.bbox[2][1], 3), "3b joint still 3")
check(near(r1.bbox[1][3], 2) and near(r1.bbox[2][3], 698), "3b top/bottom reveal 2 (no stacked neighbour)")

-- 3c) 3 doors, ends reveal 3: middle door keeps its midpoint, ends shift
local t1, t2, t3 = door(0, 600, 0, 700), door(600, 1200, 0, 700), door(1200, 1800, 0, 700)
run({ t1, t2, t3 }, gap_settings(2, 2, 3))
check(near(mid(t2, 1), 900) and near(w(t2, 1), 598), "3c middle door midpoint fixed, width 598")
check(near(t1.bbox[1][1], 3) and near(t3.bbox[2][1], 1797), "3c end reveals 3")
check(near(t2.bbox[1][1] - t1.bbox[2][1], 2) and near(t3.bbox[1][1] - t2.bbox[2][1], 2), "3c joints 2")

-- 3d) dialog: Custom radio keeps the current reveal, typing Ends applies live,
--     Flush leaves open edges as drawn, Half returns to half the gap
t1, t2, t3 = door(0, 600, 0, 700), door(600, 1200, 0, 700), door(1200, 1800, 0, 700)
run({ t1, t2, t3 }, gap_settings(2, 2))
local rb_half, rb_equal, rb_flush, rb_custom = ctrl("create_radio_button", 1), ctrl("create_linked_radio_button", 1),
    ctrl("create_linked_radio_button", 2), ctrl("create_linked_radio_button", 3)
check(not ctrl("create_text_box", 3).enabled, "3d reveal boxes greyed unless Custom")
rb_custom.on_click(true)
check(near(t1.bbox[1][1], 1), "3d Custom starts from the current reveal (1 = half of 2)")
check(ctrl("create_text_box", 3).enabled, "3d reveal boxes enabled for Custom")
ctrl("create_text_box", 3).on_change("5")
check(near(t1.bbox[1][1], 5) and near(t3.bbox[2][1], 1795), "3d typed end reveal 5 applied")
rb_flush.on_click(true)
check(near(t1.bbox[1][1], 0) and near(t1.bbox[1][3], 0), "3d Flush leaves open edges where drawn")
rb_half.on_click(true)
check(near(t1.bbox[1][1], 1), "3d Half returns to half the gap")

-- 3e) presets: list filled, current settings recognised, picking applies, typing -> Custom
local presets = ctrl("create_drop_list", 1)
check(#presets.items == 4 and presets.items[4] == "Custom", "3e three presets plus Custom")
check(presets.items[1]:find("Shop standard: 1.5 gap, 1.5 reveal", 1, true) ~= nil, "3e shop standard label")
check(presets.selection == 2, "3e 2 mm gaps + half reveal recognised as Tight")
presets.on_change(presets.items[2], 2)              -- Tight: 2 gap, 1 reveal
check(near(t2.bbox[1][1] - t1.bbox[2][1], 2) and near(t1.bbox[1][1], 1), "3e Tight applied")
check(presets.selection == 2, "3e Tight selected")
presets.on_change(presets.items[3], 3)              -- Wide
check(near(t2.bbox[1][1] - t1.bbox[2][1], 4) and near(t1.bbox[1][1], 2), "3e Wide applied")
ctrl("create_text_box", 1).on_change("3.5")
check(presets.selection == 4, "3e typing a gap shows Custom")
ctrl("create_text_box", 1).on_change("1.5")
ctrl("create_text_box", 2).on_change("1.5")
check(presets.selection == 4, "3e 1.5 gaps with half reveal are Custom (shop standard is 1.5 ends)")
rb_custom.on_click(true)
ctrl("create_text_box", 3).on_change("1.5")
ctrl("create_text_box", 4).on_change("1.5")
check(presets.selection == 1, "3e 1.5 / 1.5 custom recognised as Shop standard")

-- 3f) Save as shop standard: 2.5 gap, flush ends becomes preset 1, persisted
ctrl("create_text_box", 1).on_change("2.5")
ctrl("create_text_box", 2).on_change("2.5")
rb_flush.on_click(true)
ctrl("create_button", 1).on_click()
check(presets.items[1]:find("Shop standard: 2.5 gap, flush ends", 1, true) ~= nil, "3f label updated")
check(presets.selection == 1, "3f now matches shop standard")
check(type(S.store["door_gaps_presets"]) == "table" and near(S.store["door_gaps_presets"][1].side, 2.5), "3f saved with save_values")
S.store["door_gaps_presets"] = nil

-- 3g) Patrick's run: carcass 0..2400 (16.5 ends, top/bottom panels) behind
--     doors drawn with 1.5 reveals and 3 mm joints. Half of a 1.5 gap must
--     give 0.75 from the CARCASS, not 0.75 more than drawn.
local function block(x0, x1, y0, y1, z0, z1) return { kind = "block", bbox = { { x0, y0, z0 }, { x1, y1, z1 } } } end
scene = {
    block(0, 16.5, 18, 600, 0, 720), block(2383.5, 2400, 18, 600, 0, 720),          -- run ends
    block(1200 - 16.5, 1200 + 16.5, 18, 600, 0, 720),                                -- middle partition
    block(16.5, 1183.5, 18, 600, 0, 16.5), block(16.5, 1183.5, 18, 600, 703.5, 720), -- bottom/top, cab 1
    block(1216.5, 2383.5, 18, 600, 0, 16.5), block(1216.5, 2383.5, 18, 600, 703.5, 720),
    block(16.5, 2383.5, 590, 600, 16.5, 703.5),                                      -- back (too deep)
    block(0, 2400, 18, 620, 720, 740),                                                -- benchtop above
}
local k1, k2, k3, k4 = door(1.5, 598.5, 1.5, 718.5), door(601.5, 1198.5, 1.5, 718.5),
                       door(1201.5, 1798.5, 1.5, 718.5), door(1801.5, 2398.5, 1.5, 718.5)
run({ k1, k2, k3, k4 }, gap_settings(1.5, 1.5))                 -- half the gap
check(near(k1.bbox[1][1], 0.75) and near(k4.bbox[2][1], 2399.25), "3g half: ends 0.75 from carcass")
check(near(k2.bbox[1][1] - k1.bbox[2][1], 1.5) and near(k3.bbox[1][1] - k2.bbox[2][1], 1.5), "3g joints 1.5")
check(near(w(k1, 1), 598.5) and near(w(k2, 1), 598.5), "3g every door 598.5")
check(near(k1.bbox[1][3], 0.75) and near(k1.bbox[2][3], 719.25), "3g top/bottom 0.75 from carcass")
check(S.last_data.stats.no_carcass == 0, "3g carcass found for every open edge")
run({ k1, k2, k3, k4 }, gap_settings(9, 9))                    -- reopens with this set's settings
local dl = ctrl("create_drop_list", 1)
dl.on_change(dl.items[1], 1)                                     -- pick Shop standard
check(near(k1.bbox[1][1], 1.5) and near(k4.bbox[2][1], 2398.5), "3g shop standard: ends 1.5 from carcass")
check(near(k1.bbox[1][3], 1.5) and near(k1.bbox[2][3], 718.5), "3g shop standard: top/bottom 1.5")
check(near(k2.bbox[1][1] - k1.bbox[2][1], 1.5), "3g shop standard: joints 1.5")
check(near(w(k1, 1), 597.75) and near(w(k2, 1), 598.5), "3g end doors 597.75, middle 598.5")
ctrl("create_linked_radio_button", 2).on_click(true)            -- Flush
check(near(k1.bbox[1][1], 0) and near(k1.bbox[2][3], 720), "3g flush: flush with carcass")
ctrl("create_linked_radio_button", 1).on_click(true)            -- Equal
check(near(k1.bbox[1][1], 1.5) and near(k4.bbox[2][1], 2398.5) and near(k1.bbox[2][3], 718.5), "3g equal: reveals = gap (1.5)")
ctrl("create_text_box", 1).on_change("2")
check(near(k1.bbox[1][1], 2) and near(k2.bbox[1][1] - k1.bbox[2][1], 2), "3g equal follows the gap (2 / 2)")
ctrl("create_text_box", 1).on_change("1.5")
check(ctrl("create_drop_list", 1).selection == 1, "3g 1.5 + Equal is the Shop standard preset")

-- 3h) size overlay: one chain along the top: reveal, door, gap ... door, reveal
local texts = {}
for _, h in ipairs(hl) do table.insert(texts, h.text) end
check(table.concat(texts, " ") == "1.5 597.75 1.5 598.5 1.5 598.5 1.5 597.75 1.5", "3h overlay chain: " .. table.concat(texts, " "))
check(hl[1] and near(hl[1].c1[1], 0) and near(hl[1].c2[1], 1.5) and near(hl[1].c1[3], 718.5 + 60) and near(hl[1].c1[2], 0),
      "3h overlay sits 60 above the top, on the front face, starting at the carcass edge")
ctrl("create_check_box", 3).on_click(false)                    -- Show sizes off
check(#hl == 0, "3h unticking 'Show sizes' clears the overlay")
ctrl("create_check_box", 3).on_click(true)
check(#hl == 9, "3h ticking it draws it again")
scene = {}

-- 3i) Real model (an outfeed table): INSET doors in line with the end
--     panels, with a division behind the joint. v0.5 took the division as
--     the left door's carcass edge and collapsed the door to 10 mm.
--     Part boxes from the real model.
local outfeed = {
    { "Top",         { 4813.34, 0.0, 923.7 }, { 6313.34, 550.0, 940.0 } },
    { "End_LH",      { 4813.34, 0.0, 30.0 }, { 4829.64, 550.0, 923.7 } },
    { "End_RH",      { 6147.04, 0.0, 30.0 }, { 6163.34, 550.0, 923.7 } },
    { "Bottom",      { 4829.64, 0.0, 100.0 }, { 6147.04, 550.0, 116.3 } },
    { "Back",        { 4829.64, 533.7, 116.3 }, { 6147.04, 550.0, 923.7 } },
    { "Div",         { 5472.04, 18.0, 116.3 }, { 5488.34, 533.7, 923.7 } },
    { "Adj_Shelf",   { 4830.64, 18.0, 511.85 }, { 5471.04, 533.7, 528.15 } },
    { "Fixed_Shelf", { 5488.34, 18.0, 548.6 }, { 6147.04, 533.7, 564.9 } },
    { "Door_LH",     { 4831.64, -3.3, 117.3 }, { 5480.19, 15.0, 922.7 } },
    { "DBottom",     { 5500.94, 17.9, 127.3 }, { 6134.24, 517.9, 143.6 } },
    { "DSide",       { 5500.94, 17.9, 143.6 }, { 5517.24, 517.9, 543.6 } },
    { "DSide",       { 6117.94, 17.9, 143.6 }, { 6134.24, 517.9, 543.6 } },
    { "DFront",      { 5517.24, 17.9, 143.6 }, { 6117.94, 34.2, 543.6 } },
    { "DBack",       { 5517.24, 501.6, 143.6 }, { 6117.94, 517.9, 543.6 } },
    { "DF1",         { 5484.19, -0.6, 118.3 }, { 6145.04, 15.7, 564.9 } },
    { "Brace",       { 6163.34, 172.47, 773.7 }, { 6313.34, 188.77, 923.7 } },
    { "Brace",       { 6163.34, 361.23, 773.7 }, { 6313.34, 377.53, 923.7 } },
}
scene = {}
local od = {}
for _, r in ipairs(outfeed) do
    local e = { kind = "block", name = r[1], bbox = { { r[2][1], r[2][2], r[2][3] }, { r[3][1], r[3][2], r[3][3] } } }
    if r[1] == "Door_LH" or r[1] == "DF1" then od[r[1]] = e else table.insert(scene, e) end
end
run({ od.Door_LH, od.DF1 }, gap_settings(1.5, 1.5, 1.5))      -- 1.5 gaps, 1.5 reveals (= Shop standard)
local L, R = od.Door_LH.bbox, od.DF1.bbox
check(S.last_data.stats.clamped == 0, "3i no panel collapses to the minimum size")
check(near(L[1][1], 4829.64 + 1.5) and near(R[2][1], 6147.04 - 1.5), "3i inset ends: 1.5 from the end panels' inner faces")
check(near(R[1][1] - L[2][1], 1.5), "3i joint over the division: 1.5")
check(near(L[1][3], 116.3 + 1.5) and near(L[2][3], 923.7 - 1.5), "3i door: 1.5 from Bottom and Top")
check(near(R[1][3], 116.3 + 1.5) and near(R[2][3], 564.9 - 1.5), "3i drawer front: 1.5 from Bottom, 1.5 below the shelf top")
check(S.last_data.stats.no_carcass == 0, "3i a carcass edge found for every open edge")
scene = {}

-- 4) stack of three drawer fronts touching in Z
local f1, f2, f3 = door(0, 450, 0, 200), door(0, 450, 200, 400), door(0, 450, 400, 700)
run({ f1, f2, f3 }, gap_settings(3, 3))
check(#hl == 0 and #hl_last > 0, "4 overlay cleared when the dialog closes with OK")
local vt = {}
for _, h in ipairs(hl_last) do if h.c1[3] ~= h.c2[3] then table.insert(vt, h.text) end end
check(table.concat(vt, " ") == "197 3 197 3 297", "4 stacked overlay chain up the drawer bank: " .. table.concat(vt, " "))
check(near(f2.bbox[1][3] - f1.bbox[2][3], 3) and near(f3.bbox[1][3] - f2.bbox[2][3], 3), "4 stacked gaps = 3")
check(near(mid(f2, 3), 300), "4 middle front midpoint fixed")

-- 5) 2x2 grid: side and stack both resolved
local g = { door(0, 500, 0, 400), door(500, 1000, 0, 400), door(0, 500, 400, 800), door(500, 1000, 400, 800) }
run(g, gap_settings(4, 2))
check(near(g[2].bbox[1][1] - g[1].bbox[2][1], 4), "5 side gap 4")
check(near(g[3].bbox[1][3] - g[1].bbox[2][3], 2), "5 stack gap 2")

-- 6) panel in another plane is not a neighbour (door vs panel 200 mm behind)
local p1, p2 = door(0, 600, 0, 700), door(600, 1200, 0, 700, 300, 318)
run({ p1, p2 }, gap_settings(3, 3))
check(near(p1.bbox[2][1], 598.5), "6 off-plane part ignored -> lone (1.5 each edge)")

-- 7) panel owned by another tool: gapped, history not overwritten
local o1, o2 = door(0, 600, 0, 700), door(600, 1200, 0, 700)
hist[o2] = { { cabinet = true }, "cabinet_history" }
local data = run({ o1, o2 }, gap_settings(3, 3))
check(hist[o2][2] == "cabinet_history", "7 foreign history kept")
check(near(o2.bbox[2][1] - o2.bbox[1][1], 597), "7 foreign panel still gapped")
check(data.stats.no_history == 1, "7 reported")

-- 8) hand-resized after gapping: current size becomes the new original
local h1, h2 = door(0, 600, 0, 700), door(600, 1200, 0, 700)
run({ h1, h2 }, gap_settings(3, 3))
h1.bbox[1][1] = h1.bbox[1][1] - 50   -- user widened it by hand (left edge out 50)
local m_hand = mid(h1, 1)
run({ h1, h2 }, gap_settings(3, 3))
check(near(mid(h1, 1), m_hand), "8 hand-edited panel keeps its new midpoint")
check(near(w(h2, 1), 597), "8 untouched partner keeps its original-based size")
check(near(h2.bbox[1][1] - h1.bbox[2][1], 3), "8 gap still 3 after hand edit (no double count)")
check(near(w(h1, 1), 647), "8 hand-edited width kept")
local w_after = w(h1, 1)
run({ h1, h2 }, gap_settings(3, 3))
check(near(w(h1, 1), w_after), "8 repeat run after hand edit is stable (new original stored)")

-- 9) edit extension reopens the whole set from one panel, with its settings
local e1, e2 = door(0, 600, 0, 700), door(600, 1200, 0, 700)
run({ e1, e2 }, gap_settings(5, 5))
S.store["door_gaps_settings"] = gap_settings(1, 1) -- global "last used" differs
edit_door_gaps(e2)
check(#S.last_data.panels == 2, "9 edit restores both panels")
check(near(S.last_data.gap_side, 5), "9 edit restores this set's gap, not last-used")

-- 10) dialog: typing a gap re-applies, Back to original restores and unfolds More
run({ e1, e2 }, gap_settings(3, 3))            -- reopens at 5 (the set's gap)
type_side(3.5)
check(near(e2.bbox[1][1] - e1.bbox[2][1], 3.5), "10 typed side gap applied")
ctrl("create_button", 2).on_click()            -- Back to original
check(near(w(e1, 1), 600) and near(w(e1, 3), 700), "10 Back to original restores drawn size")
check(ctrl("create_foldable_group_box", 1).checked == true, "10 More unfolds to show the unticked boxes")

-- 11) dialog layout: columns strictly increase along each row (the v1.0 bug)
local row_last, ok = 0, true
for _, c in ipairs(ctrls) do
    if c.kind ~= "set_window_title" and c.kind ~= "end_group_box" then
        local first = type(c.col) == "table" and c.col[1] or c.col
        local lastc = type(c.col) == "table" and c.col[2] or c.col
        if first <= row_last then row_last = 0 end          -- new row
        if first <= row_last then ok = false end
        row_last = (lastc == 4) and 0 or lastc
    end
end
check(ok, "11 dialog columns increase along rows")

print(string.format("%d/%d checks passed", checks - fails, checks))
if fails > 0 then os.exit(1) end
