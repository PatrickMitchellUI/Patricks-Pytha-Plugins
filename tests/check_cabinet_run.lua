-- Run from joinery-plugins/:  lua5.4 tests/check_cabinet_run.lua
local S = dofile("tests/pytha_stub.lua")
dofile("plugins/Box to Cabinet Run/main_file.lua")

local failures = 0
local function expect(ok, msg)
    print((ok and "PASS " or "FAIL ") .. msg)
    if not ok then failures = failures + 1 end
end

local function fresh(L, D, H, n)
    local d = {}
    merge_data(default_data, d)
    d.kicker = { enabled = true, height = 100, setback = 50, front_on = true, front_thickness = 18, back_on = true }
    d.materials = { carcass_thickness = 18, door_thickness = 18, benchtop_thickness = 38, benchtop_on = true }
    d.widths, d.fronts, d.shelves = {}, {}, {}
    d.min, d.max = { 0, 0, 0 }, { L, D, H }
    d.depth_axis, d.length_axis = 2, 1
    d.overall_height, d.overall_depth = H, D
    d.cab_count = n
    ensure_arrays(d)
    return d
end

local function sum(t) local s = 0 for _, v in ipairs(t) do s = s + v end return s end

-- 1. the original bug: 2000 / 4 cabinets must be exactly 500 each
local d = fresh(2000, 600, 900, 4)
for i, w in ipairs(d.widths) do expect(math.abs(w - 500) < 1e-9, "even division cab " .. i .. " = 500") end

-- 2. geometry is collision-free and rib count = cabinets + 1
for _, n in ipairs({ 1, 2, 4, 7 }) do
    S.created = {}
    local r = fresh(2400, 600, 900, n)
    build_run(r)
    local ribs = 0
    for _, p in ipairs(S.created) do
        if p.name and p.name:match("_Web$") then ribs = ribs + 1 end
    end
    expect(#S.check(S.created) == 0, n .. " cabinets: no collisions")
    expect(ribs == n + 1, n .. " cabinets: " .. ribs .. " kicker ribs (want " .. (n + 1) .. ")")
end

-- 3. cascading width edits never leave a gap
local c = fresh(2400, 600, 900, 4)
cascade_set_width(c, 2, 800)
expect(math.abs(sum(c.widths) - 2400) < 1e-9, "cascade keeps total at 2400")
c.last_source = 1
cascade_set_width(c, 4, 700)
expect(math.abs(sum(c.widths) - 2400) < 1e-9, "last-cabinet edit keeps total at 2400")

-- 4. edit round trip: history saved on the group and restored exactly
S.created = {}
local e = fresh(2400, 600, 900, 3)
e.fronts = { "door_lh", "drawer", "double" }
build_run(e)
local g1 = e.group
local back = S.histories["cabinet_run_history"][g1]
expect(back ~= nil and back.fronts[3] == "double", "history restored from group")
build_run(e)
local removed = 0
for _, m in ipairs(g1.members) do for _, x in ipairs(S.deleted) do if x == m then removed = removed + 1 break end end end
expect(removed == #g1.members, "rebuild deletes every old group member")

-- 5. dialog runs end to end; group boxes balance
local dlg = S.mock_dialog()
local ok, err = pcall(cabinet_run_dialog, dlg, fresh(2400, 600, 900, 4))
expect(ok, "dialog builds without error " .. tostring(err or ""))
local opens, closes = 0, 0
for _, l in ipairs(dlg.log) do
    if l:match("^create_group_box") or l:match("^create_foldable_group_box") then opens = opens + 1 end
    if l:match("^end_group_box") then closes = closes + 1 end
end
expect(opens == closes and opens > 0, "group boxes balanced (" .. opens .. ")")

print(failures == 0 and "\nALL PASSED" or ("\n" .. failures .. " FAILED"))
os.exit(failures == 0 and 0 or 1)
