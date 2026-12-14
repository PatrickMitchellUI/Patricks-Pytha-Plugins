-- Block to Joinery Wall smoke test (carcass thickness option). Run from joinery-plugins/:
--   lua5.3 tests/check_joinery_wall.lua
local S = dofile("tests/pytha_stub.lua")

local ctrls, last_data = {}, nil
local while_open = nil   -- optional function run while the fake dialog is "open"
pyui.run_modal_dialog = function(fn, data)
    last_data = data
    ctrls = {}
    local dlg = S.mock_dialog()
    local mt = getmetatable(dlg)
    local idx = mt.__index
    mt.__index = function(t, k)
        local f = idx(t, k)
        return function(self, col, text)
            local c = f(self, col, text)
            c.items = c.items or {}
            function c:insert_control_item(x) table.insert(self.items, x) end
            function c:set_control_selection(i) self.selection = i end
            table.insert(ctrls, { kind = k, col = col, c = c })
            return c
        end
    end
    fn(dlg, data)
    if while_open then local f = while_open; while_open = nil; f() end
end
pyui.format_length = function(v) return (string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")) end
pyui.parse_length = function(t) return tonumber(t) end
pyui.alert = function(msg) table.insert(S.alerts, msg) end
S.alerts = {}

dofile("plugins/Block to Joinery Wall/main_file.lua")

local fails, checks = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then fails = fails + 1; print("FAIL: " .. msg) end
end
local function near(a, b) return math.abs(a - b) < 1e-6 end
local function ctrl(kind, n)
    local i = 0
    for _, c in ipairs(ctrls) do if c.kind == kind then i = i + 1; if i == n then return c.c end end end
end
local function named(name)
    local out = {}
    for _, p in ipairs(last_data.parts) do if p.name == name then table.insert(out, p) end end
    return out
end
local function block(lx, ly, lz)
    return { kind = "block", bbox = { { 0, 0, 0 }, { lx, ly, lz } } }
end

-- 1) a new wall: 2400 long (x), 100 deep (y), 2400 high, default 16.5 carcass
S.store = {}
S.next_selection = { block(2400, 100, 2400) }
main()
local top, bottom, ribs = named("Wall_Top_Plate")[1], named("Wall_Bottom_Plate")[1], named("Wall_Rib")
check(top and near(top.h, 16.5) and near(bottom.h, 16.5), "1 default plates 16.5")
check(#ribs == 4 and near(ribs[1].l, 16.5), "1 default ribs 16.5 thick")
local list, box = ctrl("create_drop_list", 1), ctrl("create_text_box", 1)
check(list and #list.items == 5 and list.items[5] == "Custom", "1 drop list: four sizes + Custom")
check(list.selection == 1 and not box.enabled, "1 16.5 selected, custom box greyed")

-- 2) pick 18: plates, ribs and the last rib's position follow
list.on_change(list.items[2], 2)
top, ribs = named("Wall_Top_Plate")[1], named("Wall_Rib")
check(near(top.h, 18) and near(top.origin[3], 2400 - 18), "2 top plate 18, flush with the top")
check(near(ribs[1].l, 18) and near(ribs[1].h, 2400 - 36), "2 ribs 18 thick, let in between 18 plates")
check(near(ribs[4].origin[1], 2400 - 18), "2 last rib flush with the wall end")
local bad = S.check(last_data.parts)
check(#bad == 0, "2 no overlapping or degenerate parts: " .. table.concat(bad, ", "))

-- 3) Custom: box enabled, typed size used
list.on_change("Custom", 5)
check(box.enabled, "3 Custom enables the box")
box.on_change("22")
check(near(named("Wall_Top_Plate")[1].h, 22) and near(named("Wall_Rib")[1].l, 22), "3 custom 22 applied")

-- 4) 33 (2 x 16.5): faces still use their own thickness
list.on_change(list.items[4], 4)
local front = named("Wall_Front_Face")[1]
check(near(named("Wall_Rib")[1].l, 33) and near(front.w, 16.5), "4 carcass 33, front face stays 16.5")

-- 5) the last-used size seeds the next new wall (saved when the dialog closes)
S.next_selection = { block(2400, 100, 2400) }
while_open = function() local l = ctrl("create_drop_list", 1); l.on_change(l.items[4], 4) end
main()
check(S.store["block_to_joinery_wall_settings"].frame_thickness == 33, "5 carcass thickness saved as last used")
S.next_selection = { block(1800, 90, 2400) }
main()
check(near(named("Wall_Rib")[1].l, 33) and ctrl("create_drop_list", 1).selection == 4, "5 next new wall opens at 33")

-- 6) an older wall (history without frame_thickness) reopens at 16.5,
--    not at whatever the last run used
local old_group = { kind = "group", members = {} }
S.histories["wall_history"] = S.histories["wall_history"] or {}
S.histories["wall_history"][old_group] = {
    group = old_group, parts = {}, depth_axis = 2, length_axis = 1,
    min = { 0, 0, 0 }, max = { 1200, 100, 2400 }, rib_count = 3,
    front_on = true, front_thickness = 16.5, back_on = false, back_thickness = 16.5,
    holes_on = false, hole_size = 8, hole_qty = 1, hole_location = "middle",
}
edit_wall(old_group)
check(near(named("Wall_Rib")[1].l, 16.5) and near(named("Wall_Top_Plate")[1].h, 16.5),
      "6 old wall without a saved carcass thickness rebuilds at 16.5")

-- 7) too thick for the block: refused with the usual alert, nothing built
S.alerts = {}
S.next_selection = { block(600, 100, 30) }
S.store = {}
main()
ctrl("create_drop_list", 1).on_change("33", 4)
check(#S.alerts > 0, "7 33 mm plates in a 30 mm high block are refused")

-- 8) dialog layout: the carcass row is label (1), drop list (2-3), custom box (4)
local first = ctrls[2]
local function cols(c) return type(c.col) == "table" and (c.col[1] .. "-" .. c.col[2]) or tostring(c.col) end
check(first and first.kind == "create_label" and cols(first) == "1"
      and ctrls[3].kind == "create_drop_list" and cols(ctrls[3]) == "2-3"
      and ctrls[4].kind == "create_text_box" and cols(ctrls[4]) == "4",
      "8 carcass row: label, drop list (cols 2-3), custom box (col 4)")

print(string.format("%d/%d checks passed", checks - fails, checks))
if fails > 0 then os.exit(1) end
