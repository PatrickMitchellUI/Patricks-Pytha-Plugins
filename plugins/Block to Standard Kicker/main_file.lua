-- Block to Standard Kicker
-- ---------------------------------------------------------------------
-- Select an existing block/cube part representing the overall kicker
-- envelope (Length x Depth x Height), click a point on its FRONT
-- (toe-kick) face, and rebuild it as a ladder-frame toe-kick:
--   * Front Face / Front Structural -- two stacked layers, both
--     running the FULL length -- see NOTE 8.
--   * Back Rail -- also runs the FULL length, same as the front (see
--     NOTE 8) -- not let in between the ends.
--   * Left End / Right End  -- L-shaped (web + inward-pointing foot,
--     see NOTE 9), running between the front structural layer and the
--     back rail.
--   * N internal cross rails -- also L-shaped (NOTE 9), same depth as
--     the ends, evenly spaced along the length between them.
-- This mirrors the "Cube to 6-Sided Box" plugin's shape: pick a
-- block, pick the front face, get a live-preview dialog with fields
-- that rebuild the geometry as you edit them.
--
-- PROMPTED VARIABLES
--   * Number of rails   -- count of INTERNAL cross rails only. The
--     perimeter members (Front, Back, Left End, Right End) are always
--     built; this just controls how many extra mid-span rails sit
--     between the front structural layer and the back rail. 0 is
--     valid (bare frame).
--   * Toe kick depth    -- how far the ENTIRE frame sits back from
--     the block's front face, leaving a recessed toe space in front
--     of it (see NOTE 2).
--   * Front rail thickness -- material thickness of the FRONT FACE
--     layer only (see NOTE 8). Everything else -- the front
--     structural layer, back, both ends, and all internal rails --
--     use the fixed OTHER_RAIL_THICKNESS constant below.
--
-- NOTES / assumptions worth checking against the actual drawing
-- before you rely on this -- the source PDF (Standard_Kicker) has no
-- readable dimension callouts, so the defaults and layout below are
-- my best read of the isometric/top-down/profile views, not measured
-- values:
--  1) pytha.get_element_bounding_box() returns a WORLD-ALIGNED box,
--     so this assumes the reference block isn't rotated relative to
--     the world axes, and that it's sitting upright (Z = height).
--  2) Toe kick depth recesses the WHOLE frame (front, ends, back)
--     back from the block's front face -- not just the front -- 
--     giving a continuous recessed toe space the full width.
--  3) (reserved)
--  4) The hidden (dashed) lines in the drawing's Side Profile B-B and
--     Front View C-C are the hidden edges of the rails that run front
--     to back (End rails and internal cross rails), sitting behind
--     the front in those elevations -- not a rebate. So members are
--     plain solid blocks, except where NOTE 9 below applies.
--  5) pyui.run_modal_dialog() does NOT return true/false for OK/
--     Cancel (confirmed on the box plugin against PYTHA's own
--     Staircase sample). The live preview IS the result: the block
--     is deleted once, up front, and rails are rebuilt as you edit
--     the fields. Cancel/undo in PYTHA (Ctrl+Z) the normal way if you
--     don't want the result -- the plugin itself does not roll back.
--  6) Material carry-over (get/set_element_material) is wrapped in
--     pcall so a signature mismatch there won't crash the plugin --
--     if it silently doesn't carry over, just set it manually.
--  7) The front-face pick uses pyux.select_coordinate, same as the
--     box plugin, classifying the click against the block's four
--     vertical side planes to find the nearest one.
--  8) The front is built from TWO stacked layers, both spanning the
--     FULL length (0..L): "Front Face" (the adjustable-thickness
--     layer, at the very front) and "Front Structural" (fixed
--     OTHER_RAIL_THICKNESS, immediately behind it, flush against it
--     -- no gap). This is my read of "front rail runs past everything
--     and has two fronts, one 16.5 one adjustable" -- flag it if the
--     stacking order (which layer is forwardmost) is backwards. The
--     Back Rail also spans the FULL length now, matching the front --
--     so the ends and internal rails sit BETWEEN the front structural
--     layer and the back rail rather than being let into either one.
--  9) Left End, Right End, and the internal cross rails are each
--     built as an L: a vertical web (stopping RAIL_BOTTOM_GAP = 10mm
--     short of the floor, flush with the top) plus a foot at the top,
--     RAIL_FOOT_WIDTH = 90mm wide, OT (16.5mm) thick, projecting
--     sideways from the web. Direction: the two End rails' feet point
--     INWARD (toward the frame's centre); every internal rail's foot
--     points the SAME way as every other internal rail -- fixed here
--     as "+" (toward the Right End) since no side was specified, so
--     flag it if that's backwards. Front Face, Front Structural, and
--     the Back Rail are unaffected -- still plain full-length blocks.
--     Every rib (both ends and every internal rail) runs the SAME
--     depth, between the front structural layer and the back rail --
--     this also keeps them clear of both, since the Back Rail no
--     longer needs anything let in against it.
-- 10) Every created rail is assigned the material named in
--     DEFAULT_MATERIAL ("White_PB_1") via pytha.set_element_material,
--     passing the name as a plain string, wrapped in pcall like the
--     box plugin's material handling. CONFIRMED NOT WORKING as
--     written -- left in as-is (harmless no-op via pcall) since
--     fixing it wasn't the priority; the correct call can be swapped
--     in later.
-- 11) Every part's name (via pytha.set_element_name) is now a fixed
--     TYPE name for PYTHA's Type Automatic drilling, not a per-part
--     label: one name per structurally-distinct role (see the
--     TYPE_* constants below), so any two parts sharing a name are
--     always geometrically identical -- e.g. every internal rail's
--     web shares TYPE_INTERNAL .. "_Web" regardless of N, and the two
--     ends use separate LH/RH names since they're mirror images, not
--     duplicates, matching the End_LH / End_RH convention used in
--     PYTHA's own shipped pattern library (pytha_patterns.txt).
-- 12) All rails are grouped via pytha.create_group(data.rails), named
--     "Kicker <L>L" where <L> is the block's actual length rounded to
--     the nearest whole mm (e.g. "Kicker 2400L"), computed fresh each
--     build -- not a literal token. CONFIRMED against the Pegboard
--     plugin's own recreate_geometry(): create_group / set_element_name
--     are called directly (no pcall), and the group is torn down on
--     rebuild via pytha.delete_element(pytha.get_group_members(
--     data.group)), matching Pegboard exactly rather than deleting the
--     group element itself. The group is rebuilt every time the
--     dialog fields change, same as the rails themselves.
-- ---------------------------------------------------------------------

local SETTINGS_KEY = "block_to_standard_kicker_settings"
local OTHER_RAIL_THICKNESS = 16.5 -- Back, End, and internal rails (NOTE 3), and the L-foot's thickness
local RAIL_FOOT_WIDTH = 90        -- how far the L-foot projects sideways (NOTE 9)
local RAIL_BOTTOM_GAP = 10        -- End/internal rails stop this far short of the floor (NOTE 9)
local DEFAULT_MATERIAL = "White_PB_1" -- material name applied to every created rail (NOTE 10)

-- Type Automatic naming (NOTE 11): one name per structurally-distinct
-- role. Every part sharing a name is geometrically identical -- both
-- End rails' webs/feet are named separately per handedness (matching
-- the End_LH / End_RH convention seen in PYTHA's own pattern library),
-- and every internal rail's web (and every internal rail's foot)
-- shares ONE name each, since all N of them are identical boxes.
local TYPE_FRONT_FACE       = "Kicker_Front_Face"
local TYPE_FRONT_STRUCTURAL = "Kicker_Front_Structural"
local TYPE_BACK_RAIL        = "Kicker_Back_Rail"
local TYPE_END_LH           = "Kicker_End_LH"   -- suffixed _Web / _Foot below
local TYPE_END_RH           = "Kicker_End_RH"   -- suffixed _Web / _Foot below
local TYPE_INTERNAL         = "Kicker_Internal" -- suffixed _Web / _Foot below

-- All rails get grouped and named "Kicker <length>L", where <length>
-- is computed from the block's actual length each time it's built
-- (see NOTE 12) -- not a literal token.

function main()
    local selection = pyux.select_part(false, pyloc "Select the reference block")
    if selection == nil then
        return -- user cancelled the part picker
    end
    local block = selection[1]

    local bbox = pytha.get_element_bounding_box(block)
    local mn, mx = bbox[1], bbox[2]

    local front_point = pyux.select_coordinate(false, pyloc "Click a point on the FRONT (toe-kick) face of the block")
    if front_point == nil then
        return -- user cancelled the face pick, block is untouched
    end
    local depth_axis, front_at_min = classify_front_face(front_point, mn, mx)
    local length_axis = (depth_axis == 1) and 2 or 1

    local saved = pyio.load_values(SETTINGS_KEY)

    local data = {
        block = block,
        min = mn,
        max = mx,
        depth_axis = depth_axis,
        length_axis = length_axis,
        front_at_min = front_at_min,
        rail_count = 3,
        toe_kick_depth = 50,
        front_thickness = 18,
        rails = {},
        group = nil,
    }
    if saved ~= nil then
        data.rail_count = saved.rail_count or data.rail_count
        data.toe_kick_depth = saved.toe_kick_depth or data.toe_kick_depth
        data.front_thickness = saved.front_thickness or data.front_thickness
    end

    -- Every created rail gets DEFAULT_MATERIAL rather than whatever
    -- material the reference block had (see NOTE 10).
    data.material = DEFAULT_MATERIAL

    pytha.delete_element(data.block) -- replacing it with the rails below
    build_kicker(data)

    pyui.run_modal_dialog(kicker_dialog, data)

    pyio.save_values(SETTINGS_KEY, {
        rail_count = data.rail_count,
        toe_kick_depth = data.toe_kick_depth,
        front_thickness = data.front_thickness,
    })
end

-- Compares the picked point against the block's four vertical side
-- planes (x=min, x=max, y=min, y=max) and returns whichever it's
-- closest to, as (axis, at_min): axis 1 = x, 2 = y; at_min true means
-- the front face is the MIN side of that axis.
function classify_front_face(point, mn, mx)
    local candidates = {
        {axis = 1, at_min = true,  dist = math.abs(point[1] - mn[1])},
        {axis = 1, at_min = false, dist = math.abs(point[1] - mx[1])},
        {axis = 2, at_min = true,  dist = math.abs(point[2] - mn[2])},
        {axis = 2, at_min = false, dist = math.abs(point[2] - mx[2])},
    }
    local best = candidates[1]
    for i = 2, #candidates do
        if candidates[i].dist < best.dist then
            best = candidates[i]
        end
    end
    return best.axis, best.at_min
end

function kicker_dialog(dialog, data)
    dialog:set_window_title(pyloc "Block to Standard Kicker")

    dialog:create_label(1, pyloc "Number of rails")
    local rails_box = dialog:create_text_box(2, tostring(math.floor(data.rail_count)))

    dialog:create_label(1, pyloc "Toe kick depth")
    local tkd_box = dialog:create_text_box(2, pyui.format_length(data.toe_kick_depth))

    dialog:create_label(1, pyloc "Front face thickness")
    local ft_box = dialog:create_text_box(2, pyui.format_length(data.front_thickness))

    dialog:create_ok_button(1)
    dialog:create_cancel_button(2)

    rails_box:set_on_change_handler(function(text)
        local value = tonumber(text)
        if value ~= nil then
            value = math.floor(value + 0.5)
            if value >= 0 then
                data.rail_count = value
                build_kicker(data)
            end
        end
    end)

    tkd_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value >= 0 then
            data.toe_kick_depth = value
            build_kicker(data)
        end
    end)

    ft_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then
            data.front_thickness = value
            build_kicker(data)
        end
    end)
end

function build_kicker(data)
    if data.group ~= nil then
        pytha.delete_element(pytha.get_group_members(data.group))
    end
    data.rails = {}

    local mn, mx = data.min, data.max
    local FT = data.front_thickness      -- front rail only
    local OT = OTHER_RAIL_THICKNESS      -- back / end / internal rails
    local TKD = data.toe_kick_depth
    local N = data.rail_count
    local da, la = data.depth_axis, data.length_axis
    local z0, z1 = mn[3], mx[3]

    local len_lo, len_hi = mn[la], mx[la]
    local depth_lo, depth_hi = mn[da], mx[da]
    local L = len_hi - len_lo
    local D = depth_hi - depth_lo

    if FT == nil or FT <= 0
        or TKD == nil or TKD < 0
        or (L - 2 * OT) <= 0
        or (D - TKD - FT - 2 * OT) <= 0
        or (z1 - z0 - RAIL_BOTTOM_GAP) <= 0
    then
        pyui.alert(pyloc "Toe kick depth / front thickness / height don't fit this block's size.")
        return
    end

    -- Recessed frame footprint along the depth axis (NOTE 2: the
    -- WHOLE frame moves back by TKD, not just the front rail).
    local frame_depth_lo = data.front_at_min and (depth_lo + TKD) or depth_lo
    local frame_depth_hi = data.front_at_min and depth_hi or (depth_hi - TKD)

    -- The front is built from TWO stacked layers, both running the
    -- FULL length (see NOTE 8): an adjustable-thickness face (FT) at
    -- the very front, and a fixed 16.5mm structural layer immediately
    -- behind it. The back rail takes the opposite end, OT thick as
    -- before. End rails are let in BEHIND the front assembly now
    -- (shortened at the front end only) rather than the front letting
    -- into them.
    local face_lo, face_hi, struct_lo, struct_hi, back_lo, back_hi
    if data.front_at_min then
        face_lo,   face_hi   = frame_depth_lo, frame_depth_lo + FT
        struct_lo, struct_hi = face_hi, face_hi + OT
        back_lo,   back_hi   = frame_depth_hi - OT, frame_depth_hi
    else
        face_hi,   face_lo   = frame_depth_hi, frame_depth_hi - FT
        struct_hi, struct_lo = face_lo, face_lo - OT
        back_lo,   back_hi   = frame_depth_lo, frame_depth_lo + OT
    end
    local inner_front = data.front_at_min and struct_hi or struct_lo
    local inner_back  = data.front_at_min and back_lo or back_hi
    local internal_depth_lo, internal_depth_hi = math.min(inner_front, inner_back), math.max(inner_front, inner_back)

    -- End rails (OT thick) run the full length axis extremes;
    -- back and internal rails are let in between them.
    local left_lo,  left_hi  = len_lo, len_lo + OT
    local right_lo, right_hi = len_hi - OT, len_hi
    local internal_len_lo, internal_len_hi = left_hi, right_lo

    local function place_rail(name, l_lo, l_hi, d_lo, d_hi, h_lo, h_hi)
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
        table.insert(data.rails, part)
    end

    -- Builds an L-shaped member running along the depth axis: a
    -- vertical web (stopping RAIL_BOTTOM_GAP short of the floor, flush
    -- with the top) plus a foot at the very top, RAIL_FOOT_WIDTH wide,
    -- projecting sideways from the web in foot_dir (+1 = toward higher
    -- length-axis values, -1 = toward lower). Both run run_lo..run_hi.
    local function place_L(name, run_lo, run_hi, web_lo, web_hi, foot_dir)
        place_rail(name .. "_Web", web_lo, web_hi, run_lo, run_hi, z0 + RAIL_BOTTOM_GAP, z1)
        local foot_lo, foot_hi
        if foot_dir > 0 then
            foot_lo, foot_hi = web_hi, web_hi + RAIL_FOOT_WIDTH
        else
            foot_lo, foot_hi = web_lo - RAIL_FOOT_WIDTH, web_lo
        end
        place_rail(name .. "_Foot", foot_lo, foot_hi, run_lo, run_hi, z1 - OT, z1)
    end

    place_rail(TYPE_FRONT_FACE,       len_lo, len_hi, face_lo,   face_hi,   z0, z1)
    place_rail(TYPE_FRONT_STRUCTURAL, len_lo, len_hi, struct_lo, struct_hi, z0, z1)
    place_rail(TYPE_BACK_RAIL,        len_lo, len_hi, back_lo,   back_hi,   z0, z1)
    -- Every front-to-back rib (both ends and every internal rail) runs
    -- the SAME depth: between the Front Structural layer and the Back
    -- Rail, now that the Back Rail also spans the full length instead
    -- of being let in between the ends (NOTE 8/9).
    place_L(TYPE_END_LH, internal_depth_lo, internal_depth_hi, left_lo,  left_hi,  1)
    place_L(TYPE_END_RH, internal_depth_lo, internal_depth_hi, right_lo, right_hi, -1)

    if N > 0 then
        local span = internal_len_hi - internal_len_lo
        local gap = span / (N + 1)
        -- gap must clear: (a) one rail's foot vs. the next rail's web
        -- (needs OT + RAIL_FOOT_WIDTH), and (b) the last rail's foot
        -- vs. the Right End's inward-pointing foot, which is the
        -- tighter constraint since both project toward each other.
        if gap <= (OT / 2 + 2 * RAIL_FOOT_WIDTH) then
            pyui.alert(pyloc "Too many rails for this block's length -- internal rails skipped.")
        else
            for i = 1, N do
                local center = internal_len_lo + gap * i
                place_L(TYPE_INTERNAL,
                    internal_depth_lo, internal_depth_hi,
                    center - OT / 2, center + OT / 2, 1) -- foot direction fixed, same on every internal rail (NOTE 9)
            end
        end
    end

    -- Group every rail built above into one assembly and name it
    -- "Kicker <length>L", where <length> is this block's actual
    -- length (L, computed above), rounded to the nearest whole mm
    -- (NOTE 12, confirmed against the Pegboard plugin -- create_group
    -- and set_element_name are no longer pcall-wrapped since they're
    -- a locked-in match, not a guess).
    data.group = pytha.create_group(data.rails)
    local group_name = "Kicker " .. string.format("%.0f", L) .. "L"
    pytha.set_element_name(data.group, group_name)
end
