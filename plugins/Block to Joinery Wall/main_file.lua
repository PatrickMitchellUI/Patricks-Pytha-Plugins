-- Block to Joinery Wall
-- ---------------------------------------------------------------------
-- Select an existing block/cube part representing the overall wall
-- envelope (Length x Depth x Height), and rebuild it as a framed
-- joinery wall (carcass thickness selectable, 16.5mm by default):
--   * Top Plate / Bottom Plate -- run the FULL length, capping the
--     frame at the very top and bottom of the height.
--   * N ribs -- vertical members let in BETWEEN the two plates,
--     evenly spaced along the length, with ribs at both ends (NOTE 4),
--     optionally drilled with pass-through holes (NOTE 10).
--   * Front Face / Back Face -- optional full-height, full-length
--     skins, independently toggleable with their own thickness.
-- This mirrors the "Block to Standard Kicker" plugin's shape: pick a
-- block, get a live-preview dialog with fields that rebuild the
-- geometry as you edit them.
--
-- PROMPTED VARIABLES
--   * Carcass thickness -- thickness of the Top Plate, Bottom Plate and
--     every rib. Drop list of common sizes (16.5 / 18 / 25 / 33) or
--     Custom with its own box (NOTE 3).
--   * Number of ribs   -- count of vertical ribs between the plates.
--     0 is valid (bare top/bottom plates, no studs). Not explicitly
--     requested, but added since the ribs can't be built without a
--     count -- flag it if you wanted fixed on-centre spacing instead.
--   * Front face (on/off) + Front thickness -- toggles whether a skin
--     is built on the depth-axis MIN side, and its thickness.
--   * Back face (on/off) + Back thickness -- same, on the MAX side.
--   * Holes in ribs (on/off) + Hole size + Hole quantity + Hole
--     location (Top / Middle / Bottom / Spread) -- see NOTE 10.
--
-- NOTES / assumptions:
--  1) pytha.get_element_bounding_box() returns a WORLD-ALIGNED box,
--     so this assumes the reference block isn't rotated relative to
--     the world axes, and that it's sitting upright (Z = height).
--  2) NO front-face pick is done here, unlike the kicker plugin.
--     Instead, whichever horizontal axis (X or Y) has the SMALLER
--     extent is treated as "depth", the other as "length" -- a wall
--     is reliably much longer than it is deep, so this should be a
--     safe heuristic without an extra click. "Front" is then just
--     assigned to the MIN side of the depth axis and "Back" to the
--     MAX side (arbitrary, since there's no toe-kick-style direction
--     that matters here) -- if that's backwards once built, just
--     swap which toggle/thickness you're using for which physical
--     side.
--  3) The carcass thickness (data.frame_thickness, default
--     MATERIAL_THICKNESS = 16.5mm) applies to the Top Plate, Bottom
--     Plate, and every rib. Front/Back face thickness are independent
--     dialog fields, defaulted to 16.5mm but freely adjustable.
--     Walls saved before this option existed have no frame_thickness in
--     their history and rebuild at 16.5mm.
--  4) Rib placement: for N >= 2, ribs sit AT both ends (flush with
--     the plates' own ends) plus evenly spaced between them, matching
--     standard stud-wall framing practice (end studs support the
--     plate ends and the skin panels' edges) -- not evenly spaced
--     with a gap at each end the way the kicker's internal rails are.
--     N == 1 centres a single rib. This is my interpretation of
--     "ribs that sit in between" -- flag it if you wanted the
--     kicker-style gapped spacing instead.
--  5) Front Face / Back Face span the FULL height (over the plates
--     too), not just the gap between them -- the standard way a skin
--     panel wraps a stud frame. Both skins sit WITHIN the original
--     block's depth (the frame's depth shrinks to make room), so the
--     overall assembly never exceeds the reference block's envelope.
--  6) Every part is assigned the material named in DEFAULT_MATERIAL
--     ("White_PB_1"), wrapped in pcall -- same unverified-signature
--     caveat as the kicker plugin (it's a plain-string guess for
--     pytha.set_element_material; confirmed not reliably working
--     there either).
--  7) All parts are grouped via pytha.create_group(data.parts), named
--     "Wall <L>L" (the block's actual length, rounded to the nearest
--     whole mm). CONFIRMED against the Pegboard plugin's own
--     recreate_geometry(): it calls the exact same
--     pytha.create_group(elements_table) /
--     pytha.set_element_name(group, name) pair, so those two calls
--     are no longer pcall-wrapped here -- they're locked in, not a
--     guess. Per-instance editing is now implemented the same way
--     Pegboard does it: build_wall() also calls
--     pytha.set_element_history(data.group, data, "wall_history")
--     on every rebuild, group deletion on rebuild goes through
--     pytha.get_group_members(data.group) (matching Pegboard exactly,
--     rather than deleting the group element directly), and
--     edit_wall(element) below reads that history back via
--     pytha.get_element_history() and reopens the dialog on the
--     SAME group -- so re-selecting an existing wall for editing
--     restores its own settings, not the last-used global ones.
--     config.xml now declares an <extension type="edit"> pointing at
--     edit_wall, id "wall_history", matching Pegboard's config.xml
--     exactly. The separate pyio.save_values/load_values(SETTINGS_KEY)
--     channel is kept alongside this for a DIFFERENT purpose --
--     seeding sensible defaults for a brand-new wall -- exactly the
--     dual-persistence split Pegboard itself uses (default_dimensions
--     vs pegboard_history).
--  8) Every part's name (via pytha.set_element_name) is a fixed TYPE
--     name for PYTHA's Type Automatic drilling: Wall_Top_Plate,
--     Wall_Bottom_Plate, Wall_Rib (shared across all N ribs, since
--     they're always identical boxes), Wall_Front_Face, Wall_Back_Face.
--     Any two parts sharing a name are always geometrically identical.
--  9) pyui.run_modal_dialog() does NOT return true/false for OK/
--     Cancel. The live preview IS the result: the block is deleted
--     once, up front, and parts are rebuilt as you edit the fields.
--     Cancel/undo in PYTHA (Ctrl+Z) the normal way if you don't want
--     the result -- the plugin itself does not roll back.
-- 10) HOLES -- mechanism confirmed against Anthropic's PYTHA-supplied
--     Pegboard plugin (Pegboard_V1_205), which drills exactly this
--     kind of hole. PYTHA doesn't cut holes via boolean subtraction at
--     all: you build a 2D cross-section as a set of "loops" --
--     an outer boundary loop plus one inner loop per hole -- via
--     pytha.create_polygon_ex(loops, {0,0,0}), then extrude that
--     cross-section into a solid via pytha.create_profile(face,
--     thickness), which returns a table of resulting element(s).
--     A loop is {points, segment_descriptors}: the outer boundary is
--     4 corner points with 4 empty {} descriptors (straight edges); a
--     hole is 2 points spanning the diameter with two
--     {angle=-180, segments=-24} descriptors, which bulges each of
--     the two "edges" into a half-circle -- together a full circle,
--     exactly as Pegboard encodes each peg hole.
--     Each rib's hole cross-section is built in the DEPTH x HEIGHT
--     plane (at the rib's fixed length-axis position) and extruded
--     along the LENGTH axis by MT (the rib's own 16.5mm thickness) --
--     so holes run through the rib's THICKNESS, not its depth, per
--     your correction. Ribs with no holes still use the plain
--     pytha.create_block() path (NOTE 3) -- the polygon/profile route
--     only kicks in when holes are actually needed.
--     REMAINING GUESS: which direction create_profile's signed
--     thickness extrudes. Pegboard extrudes with a NEGATIVE thickness
--     from a face built in the X-Z plane; mine builds the face in the
--     Y-Z plane (a different pair of axes) and extrudes with a
--     POSITIVE thickness, by analogy with pytha.create_block()'s own
--     positive-extent convention -- but I can't confirm the sign
--     without seeing it run. If a rib appears offset by its own
--     thickness (overlapping its neighbour, or not meeting the plate
--     ends correctly), flip the sign passed to create_profile in
--     place_rib_with_holes() below.
-- 11) Hole LOCATION clusters the requested quantity within a third of
--     the rib's usable height (Top/Bottom = top/bottom third, Middle
--     = centre third, Spread = the full usable height), evenly spaced
--     within that band, ends included -- this is the least-specified
--     part of your request, so it's my interpretation, not a
--     standard. Every hole's edge is required to clear the top/bottom
--     plates by HOLE_EDGE_OFFSET (100mm) regardless of location mode
--     or diameter -- this shrinks the usable band all four modes draw
--     from, rather than being a separate override. hole_positions()
--     below is pure geometry (no uncertain API calls) and is fully
--     tested.
-- ---------------------------------------------------------------------

local SETTINGS_KEY = "block_to_joinery_wall_settings"
local MATERIAL_THICKNESS = 16.5       -- default carcass thickness: Top Plate, Bottom Plate, every rib (NOTE 3)
local CARCASS_SIZES = { 16.5, 18, 25, 33 } -- drop-list presets (33 = 2 x 16.5); last entry is "Custom"
local DEFAULT_MATERIAL = "White_PB_1" -- material name applied to every created part (NOTE 6)

local TYPE_TOP_PLATE    = "Wall_Top_Plate"
local TYPE_BOTTOM_PLATE = "Wall_Bottom_Plate"
local TYPE_RIB          = "Wall_Rib"
local TYPE_FRONT_FACE   = "Wall_Front_Face"
local TYPE_BACK_FACE    = "Wall_Back_Face"

local HOLE_LOCATIONS = {"top", "middle", "bottom", "spread"} -- NOTE 10
local HOLE_EDGE_OFFSET = 100 -- holes must clear the top/bottom plates by at least this much (NOTE 11)

-- Global (not local) to match Pegboard's own default_data pattern --
-- main() and edit_wall() both start from this and layer saved/
-- history values on top via merge_data(), so adding a new field later
-- doesn't break editing older walls that predate it (see Pegboard's
-- own comment on merge_data).
default_data = {
    parts = {},
    group = nil,
    depth_axis = 2,
    length_axis = 1,
    min = {0, 0, 0},
    max = {0, 0, 0},
    rib_count = 4,
    frame_thickness = MATERIAL_THICKNESS,
    front_on = true,
    front_thickness = MATERIAL_THICKNESS,
    back_on = true,
    back_thickness = MATERIAL_THICKNESS,
    holes_on = false,
    hole_size = 8,
    hole_qty = 1,
    hole_location = "middle",
    material = DEFAULT_MATERIAL,
}

function merge_data(merge_from, merge_to)
    for i, k in pairs(merge_from) do
        merge_to[i] = k
    end
end

-- A fresh copy of default_data for each run. Using default_data itself
-- (as before) let one wall's settings leak into the next run and into
-- older walls reopened with Edit whose history lacks a newer field.
local function fresh_data()
    local d = {}
    for k, v in pairs(default_data) do
        if type(v) == "table" then
            local t = {}
            for i, x in pairs(v) do t[i] = x end
            d[k] = t
        else
            d[k] = v
        end
    end
    return d
end

function main()
    local selection = pyux.select_part(false, pyloc "Select the reference block")
    if selection == nil then
        return -- user cancelled the part picker
    end
    local block = selection[1]

    local bbox = pytha.get_element_bounding_box(block)
    local mn, mx = bbox[1], bbox[2]

    local data = fresh_data()

    -- Auto-detect depth axis: whichever horizontal axis is SHORTER
    -- (NOTE 2). No face pick needed.
    local extent_x = mx[1] - mn[1]
    local extent_y = mx[2] - mn[2]
    if extent_x < extent_y then
        data.depth_axis, data.length_axis = 1, 2
    else
        data.depth_axis, data.length_axis = 2, 1
    end
    data.min = mn
    data.max = mx

    -- Global "last used" defaults for a NEW wall -- separate from the
    -- per-instance history used when editing an EXISTING one (NOTE 7).
    local saved = pyio.load_values(SETTINGS_KEY)
    if saved ~= nil then
        merge_data(saved, data)
    end

    pytha.delete_element(block) -- replacing it with the wall below
    build_wall(data)

    pyui.run_modal_dialog(wall_dialog, data)

    pyio.save_values(SETTINGS_KEY, {
        rib_count = data.rib_count,
        frame_thickness = data.frame_thickness,
        front_on = data.front_on,
        front_thickness = data.front_thickness,
        back_on = data.back_on,
        back_thickness = data.back_thickness,
        holes_on = data.holes_on,
        hole_size = data.hole_size,
        hole_qty = data.hole_qty,
        hole_location = data.hole_location,
    })
end

-- Edit Extension entry point (NOTE 7) -- config.xml wires this to
-- the "wall_history" id, matching how Pegboard's edit_pegboard is
-- wired to "pegboard_history". Re-selecting an existing wall's group
-- for editing lands here instead of main(), with its OWN settings
-- restored rather than the global last-used ones.
function edit_wall(element)
    local data = fresh_data()
    local loaded_data = pytha.get_element_history(element, "wall_history")
    if loaded_data == nil then
        pyui.alert(pyloc "No data found")
        return
    end
    merge_data(loaded_data, data)
    build_wall(data)
    pyui.run_modal_dialog(wall_dialog, data)
    build_wall(data) -- matches Pegboard's own trailing call in edit_pegboard
end

function wall_dialog(dialog, data)
    dialog:set_window_title(pyloc "Block to Joinery Wall")

    dialog:create_label(1, pyloc "Carcass thickness")
    local carcass_list = dialog:create_drop_list({2, 3})
    local carcass_box = dialog:create_text_box(4, pyui.format_length(data.frame_thickness))
    for _, size in ipairs(CARCASS_SIZES) do
        carcass_list:insert_control_item(pyui.format_length(size))
    end
    carcass_list:insert_control_item(pyloc "Custom")
    local function preset_index(value)
        for i, size in ipairs(CARCASS_SIZES) do
            if math.abs(size - value) < 1e-6 then return i end
        end
        return #CARCASS_SIZES + 1 -- Custom
    end
    local function sync_carcass()
        local i = preset_index(data.frame_thickness)
        carcass_list:set_control_selection(i)
        carcass_box:set_control_text(pyui.format_length(data.frame_thickness))
        if i <= #CARCASS_SIZES then carcass_box:disable_control() else carcass_box:enable_control() end
    end
    sync_carcass()

    dialog:create_label(1, pyloc "Number of ribs")
    local ribs_box = dialog:create_text_box(2, tostring(math.floor(data.rib_count)))

    local front_check = dialog:create_check_box({1, 2}, pyloc "Front face")
    front_check:set_control_checked(data.front_on)

    dialog:create_label(1, pyloc "Front thickness")
    local front_ft_box = dialog:create_text_box(2, pyui.format_length(data.front_thickness))

    local back_check = dialog:create_check_box({1, 2}, pyloc "Back face")
    back_check:set_control_checked(data.back_on)

    dialog:create_label(1, pyloc "Back thickness")
    local back_ft_box = dialog:create_text_box(2, pyui.format_length(data.back_thickness))

    local holes_check = dialog:create_check_box({1, 2}, pyloc "Holes in ribs")
    holes_check:set_control_checked(data.holes_on)

    dialog:create_label(1, pyloc "Hole size")
    local hole_size_box = dialog:create_text_box(2, pyui.format_length(data.hole_size))

    dialog:create_label(1, pyloc "Hole quantity")
    local hole_qty_box = dialog:create_text_box(2, tostring(math.floor(data.hole_qty)))

    dialog:create_label(1, pyloc "Hole location")
    local loc_top = dialog:create_radio_button(1, pyloc "Top")
    local loc_middle = dialog:create_linked_radio_button(2, pyloc "Middle")
    local loc_bottom = dialog:create_linked_radio_button(3, pyloc "Bottom")
    local loc_spread = dialog:create_linked_radio_button(4, pyloc "Spread")
    loc_top:set_control_checked(data.hole_location == "top")
    loc_middle:set_control_checked(data.hole_location == "middle")
    loc_bottom:set_control_checked(data.hole_location == "bottom")
    loc_spread:set_control_checked(data.hole_location == "spread")

    dialog:create_ok_button(1)
    dialog:create_cancel_button(2)

    carcass_list:set_on_change_handler(function(text, index)
        if CARCASS_SIZES[index] then
            data.frame_thickness = CARCASS_SIZES[index]
            sync_carcass()
            build_wall(data)
        else
            carcass_box:enable_control() -- Custom: type the size in the box
        end
    end)

    carcass_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then
            data.frame_thickness = value
            build_wall(data)
        end
    end)

    ribs_box:set_on_change_handler(function(text)
        local value = tonumber(text)
        if value ~= nil then
            value = math.floor(value + 0.5)
            if value >= 0 then
                data.rib_count = value
                build_wall(data)
            end
        end
    end)

    front_check:set_on_click_handler(function(state)
        data.front_on = state
        build_wall(data)
    end)

    front_ft_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then
            data.front_thickness = value
            build_wall(data)
        end
    end)

    back_check:set_on_click_handler(function(state)
        data.back_on = state
        build_wall(data)
    end)

    back_ft_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then
            data.back_thickness = value
            build_wall(data)
        end
    end)

    holes_check:set_on_click_handler(function(state)
        data.holes_on = state
        build_wall(data)
    end)

    hole_size_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then
            data.hole_size = value
            build_wall(data)
        end
    end)

    hole_qty_box:set_on_change_handler(function(text)
        local value = tonumber(text)
        if value ~= nil then
            value = math.floor(value + 0.5)
            if value >= 1 then
                data.hole_qty = value
                build_wall(data)
            end
        end
    end)

    loc_top:set_on_click_handler(function(state) if state then data.hole_location = "top"; build_wall(data) end end)
    loc_middle:set_on_click_handler(function(state) if state then data.hole_location = "middle"; build_wall(data) end end)
    loc_bottom:set_on_click_handler(function(state) if state then data.hole_location = "bottom"; build_wall(data) end end)
    loc_spread:set_on_click_handler(function(state) if state then data.hole_location = "spread"; build_wall(data) end end)
end

-- Computes hole centre Z positions within [usable_lo, usable_hi]
-- (a rib's full let-in height) for the given diameter/quantity/
-- location. Every hole's near edge clears usable_lo/usable_hi by at
-- least HOLE_EDGE_OFFSET (100mm), stacked on top of its own radius --
-- not a max of the two, which would let a large-diameter hole sit
-- flush against the plate with zero real clearance. Confident/tested
-- (NOTE 10/11) -- this is pure geometry, no uncertain API calls.
-- Returns {} if it doesn't fit.
function hole_positions(usable_lo, usable_hi, diameter, qty, location)
    local safe_lo = usable_lo + HOLE_EDGE_OFFSET + diameter / 2
    local safe_hi = usable_hi - HOLE_EDGE_OFFSET - diameter / 2
    if safe_hi <= safe_lo or qty == nil or qty <= 0 then
        return {}
    end
    local safe_span = safe_hi - safe_lo

    local cluster_lo, cluster_hi
    if location == "top" then
        cluster_hi, cluster_lo = safe_hi, safe_hi - safe_span / 3
    elseif location == "bottom" then
        cluster_lo, cluster_hi = safe_lo, safe_lo + safe_span / 3
    elseif location == "middle" then
        local center = (safe_lo + safe_hi) / 2
        cluster_lo, cluster_hi = center - safe_span / 6, center + safe_span / 6
    else -- "spread"
        cluster_lo, cluster_hi = safe_lo, safe_hi
    end

    local positions = {}
    if qty == 1 then
        positions[1] = (cluster_lo + cluster_hi) / 2
    else
        local step = (cluster_hi - cluster_lo) / (qty - 1)
        if step <= diameter then
            return nil -- signals "won't fit" (distinct from qty producing zero holes)
        end
        for i = 0, qty - 1 do
            positions[i + 1] = cluster_lo + step * i
        end
    end
    return positions
end

-- Builds the loop table for a rib's hole cross-section: an outer
-- rectangle (depth x height) plus one circular loop per hole,
-- centred in depth, at each Z in positions_z. Mirrors Pegboard's
-- outer_frame + circ_seg pattern exactly (NOTE 10).
local CIRC_SEG = {angle = -180, segments = -24} -- same values Pegboard uses for a full-circle hole

function rib_hole_loops(x_const, d_lo, d_hi, h_lo, h_hi, positions_z, diameter, la)
    local function make_loop_point(d_val, z_val)
        if la == 1 then
            return {x_const, d_val, z_val}
        else
            return {d_val, x_const, z_val}
        end
    end

    local outer_frame = {make_loop_point(d_lo, h_lo), make_loop_point(d_hi, h_lo), make_loop_point(d_hi, h_hi), make_loop_point(d_lo, h_hi)}
    local loops = {{outer_frame, {{}, {}, {}, {}}}}

    local d_center = (d_lo + d_hi) / 2
    for _, hz in ipairs(positions_z) do
        local p1 = make_loop_point(d_center, hz - diameter / 2)
        local p2 = make_loop_point(d_center, hz + diameter / 2)
        table.insert(loops, {{p1, p2}, {CIRC_SEG, CIRC_SEG}})
    end
    return loops
end

-- Builds a rib with holes through its thickness (the length axis) by
-- extruding a depth x height cross-section -- see NOTE 10. Returns a
-- list of created element(s) (create_profile can return more than
-- one). Falls back to a plain create_block() rib if positions_z is
-- empty (no uncertain API calls needed in that case).
function place_rib_with_holes(name, l_lo, l_hi, d_lo, d_hi, h_lo, h_hi, positions_z, diameter, la, material)
    local loops = rib_hole_loops(l_lo, d_lo, d_hi, h_lo, h_hi, positions_z, diameter, la)
    local face = pytha.create_polygon_ex(loops, {0, 0, 0})
    local profile = pytha.create_profile(face, l_hi - l_lo) -- NOTE 10: sign is a guess
    local results = {}
    for _, part in pairs(profile) do
        pytha.set_element_name(part, name)
        if material ~= nil then
            pcall(pytha.set_element_material, part, material)
        end
        table.insert(results, part)
    end
    pytha.delete_element(face)
    return results
end

function build_wall(data)
    if data.group ~= nil then
        pytha.delete_element(pytha.get_group_members(data.group))
    end
    data.parts = {}

    local mn, mx = data.min, data.max
    local da, la = data.depth_axis, data.length_axis
    local len_lo, len_hi = mn[la], mx[la]
    local depth_lo, depth_hi = mn[da], mx[da]
    local z0, z1 = mn[3], mx[3]
    local L = len_hi - len_lo
    local D = depth_hi - depth_lo
    local H = z1 - z0
    local MT = data.frame_thickness or MATERIAL_THICKNESS
    local N = data.rib_count

    local FT = data.front_on and (data.front_thickness or 0) or 0
    local BT = data.back_on and (data.back_thickness or 0) or 0

    if MT <= 0
        or (data.front_on and (data.front_thickness == nil or data.front_thickness <= 0))
        or (data.back_on and (data.back_thickness == nil or data.back_thickness <= 0))
        or (D - FT - BT) <= 0
        or (H - 2 * MT) <= 0
        or (L - MT) <= 0
    then
        pyui.alert(pyloc "These dimensions/thicknesses don't fit this block's size.")
        return
    end

    local frame_depth_lo = depth_lo + FT
    local frame_depth_hi = depth_hi - BT

    local function place(name, l_lo, l_hi, d_lo, d_hi, h_lo, h_hi)
        local x_lo, x_hi, y_lo, y_hi
        if la == 1 then
            x_lo, x_hi, y_lo, y_hi = l_lo, l_hi, d_lo, d_hi
        else
            x_lo, x_hi, y_lo, y_hi = d_lo, d_hi, l_lo, l_hi
        end
        local part = pytha.create_block(x_hi - x_lo, y_hi - y_lo, h_hi - h_lo, {x_lo, y_lo, h_lo})
        pytha.set_element_name(part, name)
        if data.material ~= nil then
            pcall(pytha.set_element_material, part, data.material)
        end
        table.insert(data.parts, part)
        return part
    end

    place(TYPE_TOP_PLATE,    len_lo, len_hi, frame_depth_lo, frame_depth_hi, z1 - MT, z1)
    place(TYPE_BOTTOM_PLATE, len_lo, len_hi, frame_depth_lo, frame_depth_hi, z0, z0 + MT)

    local hole_z_positions = nil
    if data.holes_on then
        -- The hole's LENGTH is MT (it drills through the thickness);
        -- its DIAMETER has to fit within the rib's DEPTH instead,
        -- since that's the dimension perpendicular to the drilling
        -- axis. (Previously checked against MT itself, which was
        -- left over from the old depth-wise hole orientation and
        -- rejected perfectly valid sizes like 20mm.)
        local rib_depth = frame_depth_hi - frame_depth_lo
        if data.hole_size == nil or data.hole_size <= 0 or data.hole_size >= (rib_depth - 4) then
            pyui.alert(pyloc "Hole size doesn't fit within the rib depth -- holes skipped.")
        else
            hole_z_positions = hole_positions(z0 + MT, z1 - MT, data.hole_size, data.hole_qty, data.hole_location)
            if hole_z_positions == nil then
                pyui.alert(pyloc "Too many holes for this rib's height -- holes skipped.")
            end
        end
    end

    if N > 0 then
        local positions = {}
        if N == 1 then
            positions[1] = len_lo + (L - MT) / 2
        else
            local spacing = (L - MT) / (N - 1)
            if spacing <= MT then
                pyui.alert(pyloc "Too many ribs for this block's length -- ribs skipped.")
                N = 0
            else
                for i = 0, N - 1 do
                    positions[i + 1] = len_lo + spacing * i
                end
            end
        end
        for i = 1, #positions do
            if hole_z_positions ~= nil and #hole_z_positions > 0 then
                local rib_parts = place_rib_with_holes(TYPE_RIB, positions[i], positions[i] + MT,
                    frame_depth_lo, frame_depth_hi, z0 + MT, z1 - MT,
                    hole_z_positions, data.hole_size, la, data.material)
                for _, part in ipairs(rib_parts) do
                    table.insert(data.parts, part)
                end
            else
                place(TYPE_RIB, positions[i], positions[i] + MT, frame_depth_lo, frame_depth_hi, z0 + MT, z1 - MT)
            end
        end
    end

    if data.front_on then
        place(TYPE_FRONT_FACE, len_lo, len_hi, depth_lo, depth_lo + FT, z0, z1)
    end
    if data.back_on then
        place(TYPE_BACK_FACE, len_lo, len_hi, depth_hi - BT, depth_hi, z0, z1)
    end

    -- Group every part built above into one assembly, name it, and
    -- attach this build's own settings as its edit history (NOTE 7,
    -- confirmed against the Pegboard plugin -- create_group and
    -- set_element_name are no longer pcall-wrapped since they're a
    -- locked-in match, not a guess).
    data.group = pytha.create_group(data.parts)
    local group_name = "Wall " .. string.format("%.0f", L) .. "L"
    pytha.set_element_name(data.group, group_name)
    pytha.set_element_history(data.group, data, "wall_history")
end
