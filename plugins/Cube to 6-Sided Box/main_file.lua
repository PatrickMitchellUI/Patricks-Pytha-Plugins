-- Cube to 6-Sided Box
-- ---------------------------------------------------------------------
-- Select an existing cube/block part, click a point on its FRONT face,
-- and rebuild it as six flat panels (Bottom, Top, Left, Right, Back,
-- Front) at a chosen material thickness.
--
-- The front-face pick decides the layout: Top/Bottom is always the
-- horizontal (Z) pair, and whichever of X or Y your click lands closer
-- to becomes Front/Back -- the remaining horizontal axis becomes
-- Left/Right.
--
-- JOINT ORDER
-- Each pair has its own "spans full outer size" checkbox. Checked
-- pairs outrank unchecked ones; a full-outranking pair keeps its full
-- size on the other two axes, and the pairs it outranks get let in
-- (inset by the thickness) against it. Within the checked group and
-- within the unchecked group, ties are broken by a fixed priority
-- (Top/Bottom, then Left/Right, then Front/Back).
--
-- This is deliberately a SORT rather than 3 independent yes/no
-- relationships, so it can never produce a contradictory order (e.g.
-- "A outranks B outranks C outranks A") -- there's always exactly one
-- consistent, non-clashing layout for any combination of the three
-- checkboxes. The one thing this can't do is put Front/Back ahead of
-- Left/Right while Left/Right is still ahead of Top/Bottom (i.e. the
-- specific order Front/Back > Left/Right > Top/Bottom) -- tell me if
-- you ever need that exact one and I'll add a direct ranking control.
--
-- Examples:
--   * Top/Bottom checked only (default) -- the original "ends over"
--     carcass: Top/Bottom full, Left/Right let in, Front/Back let in.
--   * Top/Bottom AND Front/Back checked, Left/Right unchecked --
--     Top/Bottom full, Front/Back full width (let in only where Top/
--     Bottom reaches), Left/Right let in against both.
--
-- The three checkbox states are remembered between runs (via
-- pyio.save_values / pyio.load_values, keyed by SETTINGS_KEY below),
-- same as the thickness.
--
-- NOTES / assumptions worth checking in PYTHA before you rely on this:
--  1) pytha.get_element_bounding_box() returns a WORLD-ALIGNED box, so
--     this assumes the reference cube isn't rotated relative to the
--     world axes, and that it's sitting upright (Top/Bottom = Z).
--  2) pyui.run_modal_dialog() does NOT return true/false for OK/Cancel
--     (confirmed against PYTHA's own Staircase sample plugin, which
--     never checks its return value). The live preview IS the result:
--     the cube is deleted once, up front, and panels are rebuilt as
--     you edit the fields. If you don't like the result, Cancel/undo
--     in PYTHA (Ctrl+Z) the normal way -- the plugin itself does not
--     try to roll anything back.
--  3) Material carry-over (get/set_element_material) is wrapped in
--     pcall so a signature mismatch there won't crash the plugin --
--     if it silently doesn't carry over, just set it manually.
--  4) The front-face pick uses pyux.select_coordinate (a confirmed,
--     simple point-pick) rather than pyux.identify_face, since I
--     couldn't verify identify_face's exact return shape. It's worth
--     switching to identify_face later if you want picking to be
--     more forgiving about exactly where on the face you click.
--  5) All six panels are grouped via pytha.create_group(data.panels),
--     named "Box <L>x<W>x<H>" (outer dimensions, rounded to the
--     nearest whole mm). Confirmed against the Pegboard plugin's own
--     recreate_geometry(): create_group / set_element_name are called
--     directly (no pcall -- this pairing is locked in, not a guess),
--     and the group is torn down on rebuild via
--     pytha.delete_element(pytha.get_group_members(data.group)),
--     matching Pegboard exactly rather than deleting the group
--     element itself.
-- ---------------------------------------------------------------------

local SETTINGS_KEY = "cube_to_6_sided_box_settings"

-- Fixed tiebreak order used within the checked group and within the
-- unchecked group.
local PAIR_KEYS = {"top_bottom", "left_right", "front_back"}

function main()
    local selection = pyux.select_part(false, pyloc "Select the reference cube")
    if selection == nil then
        return -- user cancelled the part picker
    end
    local cube = selection[1]

    local bbox = pytha.get_element_bounding_box(cube)
    local mn, mx = bbox[1], bbox[2]

    local front_point = pyux.select_coordinate(false, pyloc "Click a point on the FRONT face of the box")
    if front_point == nil then
        return -- user cancelled the face pick, cube is untouched
    end
    local front_axis, front_sign = classify_front_face(front_point, mn, mx)

    local saved = pyio.load_values(SETTINGS_KEY)

    local data = {
        cube = cube,
        min = mn,
        max = mx,
        front_axis = front_axis,
        front_sign = front_sign,
        thickness = 18,
        full_size = {
            top_bottom = true,
            left_right = false,
            front_back = false,
        },
        panels = {},
        group = nil,
    }
    if saved ~= nil then
        data.thickness = saved.thickness or data.thickness
        if saved.full_size ~= nil then
            for _, key in ipairs(PAIR_KEYS) do
                if saved.full_size[key] ~= nil then
                    data.full_size[key] = saved.full_size[key]
                end
            end
        end
    end

    local mat_ok, material = pcall(pytha.get_element_material, data.cube)
    data.material = mat_ok and material or nil

    pytha.delete_element(data.cube) -- replacing it with the panels below
    build_panels(data)

    pyui.run_modal_dialog(box_dialog, data)

    pyio.save_values(SETTINGS_KEY, {
        thickness = data.thickness,
        full_size = data.full_size,
    })
end

-- Compares a picked point against the box's X/Y bounds to decide which
-- horizontal face (never top/bottom) it's closest to.
-- Returns axis (1 = x, 2 = y) and sign (-1 = the min side, 1 = the max side).
function classify_front_face(point, mn, mx)
    local dx0 = math.abs(point[1] - mn[1])
    local dx1 = math.abs(point[1] - mx[1])
    local dy0 = math.abs(point[2] - mn[2])
    local dy1 = math.abs(point[2] - mx[2])
    local nearest = math.min(dx0, dx1, dy0, dy1)
    if nearest == dx0 then return 1, -1 end
    if nearest == dx1 then return 1, 1 end
    if nearest == dy0 then return 2, -1 end
    return 2, 1
end

-- Returns a rank table {top_bottom=1, left_right=2, front_back=3, ...}
-- with checked pairs ranked ahead of unchecked ones, in PAIR_KEYS
-- tiebreak order within each group.
-- This is a genuine sort, so it always produces a single consistent,
-- non-contradictory order; a cyclic/invalid order is not possible.
local function pair_ranks(full_size)
    local ordered = {}
    for _, key in ipairs(PAIR_KEYS) do
        if full_size[key] then table.insert(ordered, key) end
    end
    for _, key in ipairs(PAIR_KEYS) do
        if not full_size[key] then table.insert(ordered, key) end
    end
    local ranks = {}
    for rank, key in ipairs(ordered) do
        ranks[key] = rank
    end
    return ranks
end

function box_dialog(dialog, data)
    dialog:set_window_title(pyloc "Cube to 6-Sided Box")

    dialog:create_label(1, pyloc "Panel thickness")
    local thickness_box = dialog:create_text_box(2, pyui.format_length(data.thickness))

    dialog:create_label({1,2}, pyloc "Panels that span the full outer size")
    local cb_tb = dialog:create_check_box({1,2}, pyloc "Top/Bottom")
    cb_tb:set_control_checked(data.full_size.top_bottom)
    local cb_lr = dialog:create_check_box({1,2}, pyloc "Left/Right")
    cb_lr:set_control_checked(data.full_size.left_right)
    local cb_fb = dialog:create_check_box({1,2}, pyloc "Front/Back")
    cb_fb:set_control_checked(data.full_size.front_back)

    dialog:create_ok_button(1)
    dialog:create_cancel_button(2)

    thickness_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then
            data.thickness = value
            build_panels(data)
        end
    end)

    cb_tb:set_on_click_handler(function(state)
        data.full_size.top_bottom = state
        build_panels(data)
    end)

    cb_lr:set_on_click_handler(function(state)
        data.full_size.left_right = state
        build_panels(data)
    end)

    cb_fb:set_on_click_handler(function(state)
        data.full_size.front_back = state
        build_panels(data)
    end)
end

function build_panels(data)
    if data.group ~= nil then
        pytha.delete_element(pytha.get_group_members(data.group))
    end
    data.panels = {}

    local t = data.thickness
    local x0, y0, z0 = data.min[1], data.min[2], data.min[3]
    local x1, y1, z1 = data.max[1], data.max[2], data.max[3]
    local L, W, H = x1 - x0, y1 - y0, z1 - z0

    if t == nil or t <= 0 or 2 * t >= L or 2 * t >= W or 2 * t >= H then
        pyui.alert(pyloc "Thickness is too large for this cube's dimensions.")
        return
    end

    local mn = {x0, y0, z0}
    local mx = {x1, y1, z1}

    local side_axis = (data.front_axis == 1) and 2 or 1
    -- Which pair owns which axis (1=x, 2=y, 3=z) for this run.
    local axis_owner = {}
    axis_owner[3] = "top_bottom"
    axis_owner[data.front_axis] = "front_back"
    axis_owner[side_axis] = "left_right"

    local ranks = pair_ranks(data.full_size)

    local function add_panel(name, length, width, height, origin)
        local part = pytha.create_block(length, width, height, origin)
        pytha.set_element_name(part, name)
        if data.material ~= nil then
            pcall(pytha.set_element_material, part, data.material)
        end
        table.insert(data.panels, part)
    end

    -- Builds one opposing pair of panels that are thin along `thin_axis`
    -- (1=x, 2=y, 3=z). On each of the other two axes, this pair is let
    -- in (inset by t) if the pair owning that axis outranks it (lower
    -- rank number = more outer); otherwise it stays full on that axis.
    local function build_pair(key, thin_axis, name_neg, name_pos)
        local lo = {mn[1], mn[2], mn[3]}
        local hi = {mx[1], mx[2], mx[3]}
        for axis = 1, 3 do
            if axis ~= thin_axis then
                local owner = axis_owner[axis]
                if ranks[owner] < ranks[key] then
                    lo[axis] = lo[axis] + t
                    hi[axis] = hi[axis] - t
                end
            end
        end

        local dims = {hi[1] - lo[1], hi[2] - lo[2], hi[3] - lo[3]}
        dims[thin_axis] = t

        local origin_neg = {lo[1], lo[2], lo[3]}
        add_panel(name_neg, dims[1], dims[2], dims[3], origin_neg)

        local origin_pos = {lo[1], lo[2], lo[3]}
        origin_pos[thin_axis] = hi[thin_axis] - t
        add_panel(name_pos, dims[1], dims[2], dims[3], origin_pos)
    end

    build_pair("top_bottom", 3, pyloc "Bottom", pyloc "Top")
    build_pair("left_right", side_axis, pyloc "Left", pyloc "Right")

    local front_name_neg, front_name_pos
    if data.front_sign == -1 then
        front_name_neg, front_name_pos = pyloc "Front", pyloc "Back"
    else
        front_name_neg, front_name_pos = pyloc "Back", pyloc "Front"
    end
    build_pair("front_back", data.front_axis, front_name_neg, front_name_pos)

    -- Group all six panels into one assembly and name it "Box
    -- <L>x<W>x<H>" (NOTE 5, confirmed against the Pegboard plugin).
    data.group = pytha.create_group(data.panels)
    local group_name = "Box " .. string.format("%.0f", L) .. "x" .. string.format("%.0f", W) .. "x" .. string.format("%.0f", H)
    pytha.set_element_name(data.group, group_name)
end
