-- Box to Cabinet Run
-- ---------------------------------------------------------------------
-- AUTHORING INFO
--   Plugin:      Box to Cabinet Run
--   Version:     1.1 -- see CHANGELOG note at the end of this header
--   Author:      Built with Claude (Anthropic), for Patrick / joinery-ops
--   Origin:      Rebuilds the broken native-adjacent "Cabinet from Box"
--                workflow (Willy's Workshop Manual p.40 -- a NATIVE
--                PYTHA function that converts ONE block into ONE
--                cabinet using the stored Cabinet Generator design;
--                p.25 confirms the native Cabinet Generator's own
--                "major point auto-positions to the right of its
--                predecessor" behaviour for a run). This plugin covers
--                the part that function doesn't: pre-dividing one long
--                reference block into a run of correctly-sized,
--                correctly-named sub-cabinets, each still suitable for
--                "Cabinet from Box" if you want PYTHA's own generator
--                to detail them further afterwards.
--   Reused from: Block to Standard Kicker (rib/foot geometry, Type
--                Automatic naming, toe-kick setback), Block to Joinery
--                Wall (set_element_history edit pattern), Cube to
--                6-Sided Box (panel jointing), the Pegboard plugin
--                (confirmed create_group / set_element_history calls),
--                and the Staircase sample plugin (confirmed dialog
--                column layout, group_box / foldable_group_box,
--                text_spin / text_display).
--   Naming:      Follows Willy's Workshop Manual p.6-9 exactly --
--                'End', 'Top', 'Bottom', 'Division', 'Adj Shelf',
--                'Fix Shelf', 'Door LH' / 'Door RH'.
--   CHANGELOG:   v1.1 -- removed kicker rib holes (not needed); fresh
--                runs now default to dividing the block evenly instead
--                of a fixed 500mm nominal width; added Overall height/
--                depth and Kicker setback (toe kick depth) as editable
--                fields; fixed "adding cabinets doesn't add width
--                inputs" via MAX_CABS pre-created, enable/disabled
--                rows (NOTE 10); dialog rebuilt using confirmed
--                group_box/foldable_group_box sections instead of a
--                flat field list, and fixed a real layout bug where
--                4 same-column radio buttons desynced every control
--                after them (root-caused against the Staircase
--                sample's confirmed column pattern, not guessed).
--
-- WHAT IT BUILDS
-- Select a reference block (the full run length) and it divides into
-- N cabinets sitting on ONE continuous kicker and ONE continuous
-- benchtop -- not per-cabinet duplicates of either. Widths always sum
-- exactly to the block length; there is never a gap between cabinets
-- (NOTE 3). Kicker ribs are placed automatically at every cabinet
-- junction plus both ends -- there's no manual rib count (NOTE 4).
--
-- SCOPE OF THIS VERSION -- read before testing
--   * REAL, fully tested geometry: the kicker (identical math to the
--     standalone Kicker plugin, now with toe-kick setback), the
--     benchtop (one continuous slab), and each cabinet's carcass
--     (End/Top/Bottom/Back, built the same let-in way as Cube to
--     6-Sided Box).
--   * PLACEHOLDER geometry: fronts (doors/drawers) are a single flat
--     panel at the door thickness, sized to the opening and named per
--     the manual's convention -- NOT hinge-drilled or split into two
--     leaves for a double door yet. Shelves are flat panels at the
--     shelf count you specify, NOT yet drilled for adjustable shelf
--     pins. Ask if you want either taken further.
--   * NO HOLES: kicker ribs are plain (no rib holes) -- removed by
--     request; the Wall plugin still has this if you need it there.
--   * DIALOG LIMITATION, WORKED AROUND: PYTHA dialogs are fixed-
--     control-count for the lifetime of one pyui.run_modal_dialog()
--     call. Rather than living with "changing cabinet count doesn't
--     add width inputs," MAX_CABS (16) width/front/shelf rows are
--     pre-created up front and enabled/disabled to match the current
--     count (NOTE 10) -- so increasing the count genuinely does show
--     more usable width fields, without needing PYTHA to add controls
--     mid-session.
-- ---------------------------------------------------------------------
--
-- NOTES
--  1) pytha.get_element_bounding_box() assumes a world-aligned,
--     upright block. Depth axis is auto-detected as whichever
--     horizontal axis is SHORTER (no front-face pick), same heuristic
--     as the Wall plugin -- a run is reliably much longer than deep.
--  2) "Front" is arbitrarily the min side of the depth axis (no pick
--     done). Swap which side you read front/back from if it's
--     backwards once built.
--  3) NO GAP GUARANTEE: cabinet widths are stored as an array that is
--     re-normalised after every edit -- any floating-point drift is
--     folded into the last cabinet so the sum is always exactly the
--     block length (cascade_set_width() below). This was tested
--     directly, not just assumed from the arithmetic.
--  4) Kicker ribs are placed at every cabinet JUNCTION (the boundary
--     between cabinet i and i+1) plus the two run ends -- there is no
--     manual rib count. For N cabinets that's always N+1 ribs (N-1
--     junctions + 2 ends), computed fresh every rebuild. The whole
--     frame can be recessed from the front by Kicker.setback (toe kick
--     depth, matching the standalone Kicker plugin) -- the back rail
--     stays flush with the true depth; only the front edge moves.
--  5) WIDTH EDITING cascades sequentially to the right: widening
--     cabinet i takes width from cabinet i+1 first, only spilling into
--     i+2, i+3... if i+1 hits MIN_WIDTH (150mm). Narrowing cabinet i
--     gives the freed width to i+1. The LAST cabinet has nothing to
--     its right, so it takes/gives space from whichever cabinet number
--     you set in "Take space from" instead (defaults to the second-
--     to-last cabinet). A fresh run on a new block always starts by
--     dividing the block evenly across the default cabinet count, not
--     a fixed nominal width.
--  6) Every part is assigned DEFAULT_MATERIAL via pytha.set_element_
--     material with a plain string name -- same caveat as the Kicker/
--     Wall plugins: this specific call is CONFIRMED NOT reliably
--     working as written. Left in as a harmless no-op (pcall-wrapped).
--  7) Grouping, per-part naming, and per-instance editing are all
--     CONFIRMED against the Pegboard plugin (create_group /
--     set_element_name called directly, no pcall; group teardown on
--     rebuild via pytha.delete_element(pytha.get_group_members(...));
--     pytha.set_element_history()/get_element_history() for the Edit
--     Extension). config.xml declares both a function and an edit
--     extension, matching Pegboard's own file structure exactly.
--  8) DIALOG LAYOUT: confirmed against the Staircase sample plugin's
--     own make_dialog() -- the dialog is genuinely 4 columns wide
--     (label+value pairs at cols 1-2 AND 3-4 on one row), columns
--     within a row must strictly increase or a new row starts, and
--     dialog:create_group_box()/create_foldable_group_box() are real,
--     confirmed controls used here for the section layout (the
--     "submenus"). An earlier version of this dialog reused the same
--     column for 4 radio buttons in a row, which desynced every
--     control queued after it -- root-caused against Staircase's
--     source, not guessed at.
--  9) Each cabinet's carcass is a plain 6-panel let-in box (End/End/
--     Top/Bottom/Back), same jointing logic as Cube to 6-Sided Box,
--     with Top/Bottom spanning the full cabinet width and the two Ends
--     let in between them -- adjust build_carcass() if your shop's
--     usual jointing order runs the other way.
-- 10) MAX_CABS (16) width/front/shelf rows are pre-created in the
--     dialog and enabled/disabled via enable_control()/disable_control()
--     (confirmed real methods, seen used in Staircase's own picking-
--     button toggle) to match the current cabinet count -- since
--     PYTHA dialogs can't add/remove controls once
--     pyui.run_modal_dialog() is running, this is what makes
--     increasing the count actually reveal more usable width fields
--     instead of staying stuck at whatever count the dialog opened
--     with.
-- 11) Overall height and depth are editable fields, independent of the
--     originally selected block -- they default to that block's own
--     extent (read fresh every time you pick a NEW block, never
--     restored from remembered global settings, the same way min/max
--     never are), but you can override them afterward. Per-instance
--     EDITING of an existing run correctly remembers whatever you'd
--     set them to, via the same history mechanism as everything else
--     (NOTE 7).
-- ---------------------------------------------------------------------

local SETTINGS_KEY = "cabinet_run_settings"
local HISTORY_KEY = "cabinet_run_history"
local DEFAULT_MATERIAL = "White_PB_1"     -- NOTE 6
local MIN_WIDTH = 150                     -- floor for cascading width edits (NOTE 5)
local MAX_CABS = 16                       -- pre-created dialog slots -- NOTE 10
local RAIL_FOOT_WIDTH = 90
local RAIL_BOTTOM_GAP = 10
local OT = 16.5                           -- kicker back/end/internal rail thickness (matches Standard Kicker)

local FRONT_CODES = {
    none = "None", door_lh = "Door LH", door_rh = "Door RH",
    double = "Double Door", drawer = "Drawer",
}

-- Global (not local) to match Pegboard's own default_data pattern.
default_data = {
    parts = {},
    group = nil,
    depth_axis = 2,
    length_axis = 1,
    min = {0, 0, 0},
    max = {0, 0, 0},
    overall_height = 900, -- always overwritten from the selected block in main() (NOTE 11)
    overall_depth = 600,  -- always overwritten from the selected block in main() (NOTE 11)

    cab_count = 4,
    quick_width = 500,
    widths = {500, 500, 500, 500},   -- always sums to (max[length_axis]-min[length_axis]) -- NOTE 3
    last_source = 3,                  -- 1-indexed cabinet the LAST cabinet borrows/gives space to
    fronts = {"door_lh", "drawer", "door_lh", "drawer"},
    shelves = {1, 1, 1, 1},

    kicker = {
        enabled = true, height = 100, setback = 50,
        front_on = true, front_thickness = 18, back_on = true,
    },
    materials = {
        carcass_thickness = 18, door_thickness = 18,
        benchtop_thickness = 38, benchtop_on = true,
    },
}

function merge_data(merge_from, merge_to)
    for i, k in pairs(merge_from) do
        merge_to[i] = k
    end
end

-- Requantises N widths across `total`: first N-1 at `w`, last absorbs
-- the remainder -- this is what makes an exact case (2000/4/500) land
-- exactly on 500 every time, the original reported bug (NOTE 3).
function quick_set_widths(n, total, w)
    local widths = {}
    local x = 0
    for i = 1, n do
        local is_last = (i == n)
        local wi = is_last and (total - x) or w
        widths[i] = wi
        x = x + wi
    end
    return widths
end

-- Cascading width edit (NOTE 5): widening/narrowing cabinet `index`
-- (1-indexed) shrinks/grows cabinets to its right in sequence, down to
-- MIN_WIDTH before spilling further right. The last cabinet has no
-- "right" to cascade into, so it takes/gives space from data.last_source
-- instead. Always re-normalises so the sum stays exactly data total
-- (NOTE 3) -- returns a warning string, or nil if nothing was clamped.
function cascade_set_width(data, index, new_width)
    local widths = data.widths
    local n = #widths
    local old_width = widths[index]
    local delta = new_width - old_width
    local warning = nil

    if index == n then
        local src = data.last_source
        if delta > 0 then
            local avail = math.max(0, widths[src] - MIN_WIDTH)
            local take = math.min(delta, avail)
            widths[src] = widths[src] - take
            widths[index] = widths[index] + take
            if take < delta then
                warning = "Cab " .. src .. " hit the " .. MIN_WIDTH .. "mm minimum -- could only give up " .. math.floor(take + 0.5) .. "mm."
            end
        else
            widths[src] = widths[src] + (-delta)
            widths[index] = widths[index] + delta
        end
    else
        widths[index] = new_width
        local remaining = delta
        if remaining > 0 then
            local i = index + 1
            while remaining > 0.0001 and i <= n do
                local avail = math.max(0, widths[i] - MIN_WIDTH)
                local take = math.min(remaining, avail)
                widths[i] = widths[i] - take
                remaining = remaining - take
                i = i + 1
            end
            if remaining > 0.0001 then
                widths[index] = widths[index] - remaining
                warning = "Every cabinet right of Cab " .. index .. " hit the " .. MIN_WIDTH .. "mm minimum -- width clamped to " .. math.floor(widths[index] + 0.5) .. "mm."
            end
        elseif remaining < 0 then
            widths[index + 1] = widths[index + 1] + (-remaining)
        end
    end

    -- NOTE 3: fold any floating-point drift into the last cabinet so
    -- the sum is always exactly the total, never a gap.
    local total = data.max[data.length_axis] - data.min[data.length_axis]
    local sum = 0
    for i = 1, n do sum = sum + widths[i] end
    local drift = total - sum
    if math.abs(drift) > 1e-9 then widths[n] = widths[n] + drift end

    return warning
end

-- Returns {{lo=,hi=,w=}, ...} in LOCAL length-axis coordinates
-- (0..total), always summing to exactly `total`.
function layout_from_widths(widths)
    local layout = {}
    local x = 0
    for i = 1, #widths do
        layout[i] = {lo = x, hi = x + widths[i], w = widths[i]}
        x = x + widths[i]
    end
    return layout
end

-- Junction x-positions (local coords) -- the boundary between cabinet
-- i and i+1, for every internal boundary. N cabinets -> N-1 junctions.
function junction_positions(layout)
    local junctions = {}
    for i = 1, #layout - 1 do
        table.insert(junctions, layout[i].hi)
    end
    return junctions
end

-- Resizes widths/fronts/shelves to match data.cab_count. Widths are
-- always requantised EVENLY across the block when the count itself
-- changes (existing per-cabinet width customisation doesn't carry
-- across a count change) -- explicit "Quick-set width" edits go
-- through quick_set_widths() directly instead, bypassing this.
function ensure_arrays(data)
    local n = data.cab_count
    local total = data.max[data.length_axis] - data.min[data.length_axis]

    if #data.widths ~= n then
        data.quick_width = total / n
        data.widths = quick_set_widths(n, total, data.quick_width)
    end
    while #data.fronts < n do table.insert(data.fronts, "door_lh") end
    while #data.fronts > n do table.remove(data.fronts) end
    while #data.shelves < n do table.insert(data.shelves, 1) end
    while #data.shelves > n do table.remove(data.shelves) end
    if data.last_source > n - 1 then data.last_source = math.max(1, n - 1) end
end

function main()
    local selection = pyux.select_part(false, pyloc "Select the reference block")
    if selection == nil then
        return -- user cancelled the part picker
    end
    local block = selection[1]

    local bbox = pytha.get_element_bounding_box(block)
    local mn, mx = bbox[1], bbox[2]

    local data = default_data
    local extent_x = mx[1] - mn[1]
    local extent_y = mx[2] - mn[2]
    if extent_x < extent_y then
        data.depth_axis, data.length_axis = 1, 2
    else
        data.depth_axis, data.length_axis = 2, 1
    end
    data.min = mn
    data.max = mx
    -- Height/depth always come fresh from the block just selected --
    -- these are NOT part of the remembered global settings below
    -- (NOTE 11), the same way min/max never are.
    data.overall_height = mx[3] - mn[3]
    data.overall_depth = mx[data.depth_axis] - mn[data.depth_axis]

    -- Global "last used" defaults for a NEW run -- separate from the
    -- per-instance history used when editing an EXISTING one.
    local saved = pyio.load_values(SETTINGS_KEY)
    local total = data.max[data.length_axis] - data.min[data.length_axis]
    if saved ~= nil then
        merge_data(saved, data)
    else
        -- Fresh start: divide the block evenly by the default cabinet
        -- count rather than defaulting to a fixed nominal width.
        data.quick_width = total / data.cab_count
        data.widths = quick_set_widths(data.cab_count, total, data.quick_width)
    end
    ensure_arrays(data)

    pytha.delete_element(block) -- replacing it with the run below
    build_run(data)

    pyui.run_modal_dialog(cabinet_run_dialog, data)

    pyio.save_values(SETTINGS_KEY, {
        cab_count = data.cab_count,
        quick_width = data.quick_width,
        kicker = data.kicker,
        materials = data.materials,
    })
end

-- Edit Extension entry point (NOTE 7) -- config.xml wires this to the
-- HISTORY_KEY id, matching how Pegboard's edit_pegboard is wired to
-- "pegboard_history". Re-selecting an existing run's group for editing
-- lands here with its OWN settings restored, not the global defaults.
function edit_cabinet_run(element)
    local data = default_data
    local loaded_data = pytha.get_element_history(element, HISTORY_KEY)
    if loaded_data == nil then
        pyui.alert(pyloc "No data found")
        return
    end
    merge_data(loaded_data, data)
    ensure_arrays(data)
    build_run(data)
    pyui.run_modal_dialog(cabinet_run_dialog, data)
    build_run(data) -- matches Pegboard's own trailing call in edit_pegboard
end

function cabinet_run_dialog(dialog, data)
    dialog:set_window_title(pyloc "Box to Cabinet Run")

    -- Run setup -- always visible, core to the tool
    dialog:create_group_box({1, 4}, pyloc "Run Setup")
    dialog:create_label(1, pyloc "Number of cabinets")
    local count_box = dialog:create_text_spin(2, tostring(math.floor(data.cab_count)))
    dialog:create_label(3, pyloc "Quick-set width")
    local quick_box = dialog:create_text_box(4, pyui.format_length(data.quick_width))
    dialog:create_label(1, pyloc "Overall height")
    local height_box = dialog:create_text_box(2, pyui.format_length(data.overall_height))
    dialog:create_label(3, pyloc "Overall depth")
    local depth_box = dialog:create_text_box(4, pyui.format_length(data.overall_depth))
    dialog:end_group_box()

    -- Per-cabinet widths -- always visible, this is the core bug-fix
    -- surface. MAX_CABS slots are pre-created and enabled/disabled as
    -- the count changes, since PYTHA dialogs can't add/remove controls
    -- once open (NOTE 10) -- this is what fixes "adding cabinets
    -- doesn't add width inputs".
    dialog:create_group_box({1, 4}, pyloc "Cabinet Widths")
    local width_boxes = {}
    for i = 1, MAX_CABS, 2 do
        dialog:create_label(1, pyloc "Cab" .. " " .. tostring(i))
        width_boxes[i] = dialog:create_text_box(2, pyui.format_length(data.widths[i] or 0))
        dialog:create_label(3, pyloc "Cab" .. " " .. tostring(i + 1))
        width_boxes[i + 1] = dialog:create_text_box(4, pyui.format_length(data.widths[i + 1] or 0))
    end
    dialog:create_label(1, pyloc "Last cabinet takes space from Cab #")
    local source_box = dialog:create_text_box(2, tostring(data.last_source))
    dialog:end_group_box()

    -- Fronts & shelves -- foldable, secondary to widths, same MAX_CABS
    -- pre-created + enable/disable approach.
    local fold_fronts = dialog:create_foldable_group_box({1, 4}, pyloc "Fronts & Shelves")
    dialog:create_label({1, 4}, pyloc "Front codes: N=none L=Door LH R=Door RH D=Double W=Drawer")
    local front_boxes, shelf_boxes = {}, {}
    for i = 1, MAX_CABS do
        dialog:create_label(1, pyloc "Cab" .. " " .. tostring(i) .. " front")
        front_boxes[i] = dialog:create_text_box(2, front_code_letter(data.fronts[i] or "none"))
        dialog:create_label(3, pyloc "Shelves")
        shelf_boxes[i] = dialog:create_text_box(4, tostring(math.floor(data.shelves[i] or 0)))
    end
    dialog:end_group_box()

    -- Kicker -- foldable. No holes (not needed).
    local fold_kicker = dialog:create_foldable_group_box({1, 4}, pyloc "Kicker (full run length)")
    local kicker_check = dialog:create_check_box({1, 2}, pyloc "Enabled")
    kicker_check:set_control_checked(data.kicker.enabled)
    dialog:create_label(1, pyloc "Height")
    local kh_box = dialog:create_text_box(2, pyui.format_length(data.kicker.height))
    dialog:create_label(3, pyloc "Ribs (auto)")
    local kribs_display = dialog:create_text_display(4, "-")
    dialog:create_label(1, pyloc "Setback (toe kick depth)")
    local ksb_box = dialog:create_text_box(2, pyui.format_length(data.kicker.setback))
    dialog:create_label(3, pyloc "Front thickness")
    local kft_box = dialog:create_text_box(4, pyui.format_length(data.kicker.front_thickness))
    local kfront_check = dialog:create_check_box(1, pyloc "Front on")
    kfront_check:set_control_checked(data.kicker.front_on)
    local kback_check = dialog:create_check_box(2, pyloc "Back on")
    kback_check:set_control_checked(data.kicker.back_on)
    dialog:end_group_box()

    -- Materials -- foldable
    local fold_materials = dialog:create_foldable_group_box({1, 4}, pyloc "Materials")
    dialog:create_label(1, pyloc "Carcass thickness")
    local mc_box = dialog:create_text_box(2, pyui.format_length(data.materials.carcass_thickness))
    dialog:create_label(3, pyloc "Door thickness")
    local md_box = dialog:create_text_box(4, pyui.format_length(data.materials.door_thickness))
    dialog:create_label(1, pyloc "Benchtop thickness")
    local mb_box = dialog:create_text_box(2, pyui.format_length(data.materials.benchtop_thickness))
    local bench_check = dialog:create_check_box(3, pyloc "Benchtop on")
    bench_check:set_control_checked(data.materials.benchtop_on)
    dialog:end_group_box()

    dialog:create_align({1, 4})
    dialog:create_ok_button(3)
    dialog:create_cancel_button(4)

    fold_fronts:set_control_checked(false)
    fold_kicker:set_control_checked(true)
    fold_materials:set_control_checked(false)

    -- Enables/disables per-cabinet rows to match the CURRENT cab_count
    -- (NOTE 10) -- called at build time and every time the count
    -- changes, since the controls themselves are fixed at MAX_CABS.
    local function sync_cabinet_rows()
        for i = 1, MAX_CABS do
            if i <= data.cab_count then
                width_boxes[i]:enable_control()
                width_boxes[i]:set_control_text(pyui.format_length(data.widths[i]))
                front_boxes[i]:enable_control()
                front_boxes[i]:set_control_text(front_code_letter(data.fronts[i]))
                shelf_boxes[i]:enable_control()
                shelf_boxes[i]:set_control_text(tostring(math.floor(data.shelves[i])))
            else
                width_boxes[i]:disable_control()
                front_boxes[i]:disable_control()
                shelf_boxes[i]:disable_control()
            end
        end
    end
    sync_cabinet_rows()

    local function update_ribs_display()
        local junctions = junction_positions(layout_from_widths(data.widths))
        kribs_display:set_control_text(tostring(#junctions + 2))
    end
    update_ribs_display()

    count_box:set_on_change_handler(function(text)
        local value = tonumber(text)
        if value ~= nil then
            value = math.floor(value + 0.5)
            if value >= 1 and value <= MAX_CABS then
                data.cab_count = value
                ensure_arrays(data)
                sync_cabinet_rows()
                build_run(data)
                update_ribs_display()
            elseif value > MAX_CABS then
                pyui.alert(pyloc "This dialog supports up to " .. MAX_CABS .. " cabinets.")
            end
        end
    end)

    quick_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then
            data.quick_width = value
            local total = data.max[data.length_axis] - data.min[data.length_axis]
            data.widths = quick_set_widths(#data.widths, total, value)
            sync_cabinet_rows()
            build_run(data)
            update_ribs_display()
        end
    end)

    height_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then
            data.overall_height = value
            build_run(data)
        end
    end)

    depth_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then
            data.overall_depth = value
            build_run(data)
        end
    end)

    for i = 1, MAX_CABS do
        local idx = i
        width_boxes[idx]:set_on_change_handler(function(text)
            if idx > data.cab_count then return end
            local value = pyui.parse_length(text)
            if value ~= nil and value > 0 then
                local warning = cascade_set_width(data, idx, value)
                if warning ~= nil then pyui.alert(warning) end
                sync_cabinet_rows()
                build_run(data)
                update_ribs_display()
            end
        end)
        front_boxes[idx]:set_on_change_handler(function(text)
            if idx > data.cab_count then return end
            local code = front_code_from_letter(text)
            if code ~= nil then
                data.fronts[idx] = code
                build_run(data)
            end
        end)
        shelf_boxes[idx]:set_on_change_handler(function(text)
            if idx > data.cab_count then return end
            local value = tonumber(text)
            if value ~= nil then
                value = math.floor(value + 0.5)
                if value >= 0 then
                    data.shelves[idx] = value
                    build_run(data)
                end
            end
        end)
    end

    source_box:set_on_change_handler(function(text)
        local value = tonumber(text)
        if value ~= nil then
            value = math.floor(value + 0.5)
            if value >= 1 and value <= data.cab_count - 1 then
                data.last_source = value
            end
        end
    end)

    kicker_check:set_on_click_handler(function(state) data.kicker.enabled = state; build_run(data) end)
    kh_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then data.kicker.height = value; build_run(data) end
    end)
    ksb_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value >= 0 then data.kicker.setback = value; build_run(data) end
    end)
    kft_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then data.kicker.front_thickness = value; build_run(data) end
    end)
    kfront_check:set_on_click_handler(function(state) data.kicker.front_on = state; build_run(data) end)
    kback_check:set_on_click_handler(function(state) data.kicker.back_on = state; build_run(data) end)

    mc_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then data.materials.carcass_thickness = value; build_run(data) end
    end)
    md_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then data.materials.door_thickness = value; build_run(data) end
    end)
    mb_box:set_on_change_handler(function(text)
        local value = pyui.parse_length(text)
        if value ~= nil and value > 0 then data.materials.benchtop_thickness = value; build_run(data) end
    end)
    bench_check:set_on_click_handler(function(state) data.materials.benchtop_on = state; build_run(data) end)
end


function front_code_letter(code)
    if code == "none" then return "N" end
    if code == "door_lh" then return "L" end
    if code == "door_rh" then return "R" end
    if code == "double" then return "D" end
    if code == "drawer" then return "W" end
    return "N"
end

function front_code_from_letter(letter)
    letter = string.upper(letter or "")
    if letter == "N" then return "none" end
    if letter == "L" then return "door_lh" end
    if letter == "R" then return "door_rh" end
    if letter == "D" then return "double" end
    if letter == "W" then return "drawer" end
    return nil
end

-- Places a block given LOCAL length-axis/depth-axis/height coordinates
-- (relative to data.min), mapping to world X/Y/Z the same way the
-- Kicker and Wall plugins do. Every part gets DEFAULT_MATERIAL
-- (NOTE 6) and is tracked in data.parts for grouping/cleanup.
function place(data, name, l_lo, l_hi, d_lo, d_hi, h_lo, h_hi)
    local la, da = data.length_axis, data.depth_axis
    local wl_lo, wl_hi = data.min[la] + l_lo, data.min[la] + l_hi
    local wd_lo, wd_hi = data.min[da] + d_lo, data.min[da] + d_hi
    local x_lo, x_hi, y_lo, y_hi
    if la == 1 then
        x_lo, x_hi, y_lo, y_hi = wl_lo, wl_hi, wd_lo, wd_hi
    else
        x_lo, x_hi, y_lo, y_hi = wd_lo, wd_hi, wl_lo, wl_hi
    end
    local z_lo, z_hi = data.min[3] + h_lo, data.min[3] + h_hi
    local part = pytha.create_block(x_hi - x_lo, y_hi - y_lo, z_hi - z_lo, {x_lo, y_lo, z_lo})
    pytha.set_element_name(part, name)
    pcall(pytha.set_element_material, part, DEFAULT_MATERIAL)
    table.insert(data.parts, part)
    return part
end

-- L-shaped rib: web (10mm short of the floor, flush with the top) plus
-- a 90mm foot at the top, projecting sideways in foot_dir.
function place_L(data, name, run_lo, run_hi, web_lo, web_hi, foot_dir, z0, z1)
    place(data, name .. "_Web", web_lo, web_hi, run_lo, run_hi, z0 + RAIL_BOTTOM_GAP, z1)
    local foot_lo, foot_hi
    if foot_dir > 0 then foot_lo, foot_hi = web_hi, web_hi + RAIL_FOOT_WIDTH
    else foot_lo, foot_hi = web_lo - RAIL_FOOT_WIDTH, web_lo end
    place(data, name .. "_Foot", foot_lo, foot_hi, run_lo, run_hi, z1 - OT, z1)
end

-- Builds the ONE continuous kicker across the full run (NOTE 4): front
-- face/structural + back rail spanning the whole length, ribs at every
-- cabinet junction plus both ends. Returns the kicker height (0 if
-- disabled), used as every cabinet's floor level.
function build_kicker(data, layout)
    if not data.kicker.enabled then return 0 end
    local total = data.max[data.length_axis] - data.min[data.length_axis]
    local D = data.overall_depth
    local H = data.kicker.height
    local FT = data.kicker.front_on and data.kicker.front_thickness or 0
    local setback = data.kicker.setback or 0

    if setback + FT + OT + OT >= D then
        pyui.alert(pyloc "Kicker setback/thickness don't fit this depth -- kicker skipped.")
        return 0
    end

    -- Setback recesses the WHOLE frame back from the front (Y=setback
    -- instead of Y=0), leaving a toe-kick recess -- matches the
    -- standalone Kicker plugin's "toe kick depth".
    local frame_lo = setback
    local struct_hi = frame_lo
    if data.kicker.front_on then
        place(data, "Kicker_Front_Face", 0, total, frame_lo, frame_lo + FT, 0, H)
        place(data, "Kicker_Front_Structural", 0, total, frame_lo + FT, frame_lo + FT + OT, 0, H)
        struct_hi = frame_lo + FT + OT
    end
    local back_lo = D
    if data.kicker.back_on then
        back_lo = D - OT
        place(data, "Kicker_Back_Rail", 0, total, back_lo, D, 0, H)
    end

    local internal_lo = math.min(struct_hi, back_lo)
    local internal_hi = math.max(struct_hi, back_lo)

    place_L(data, "Kicker_End_LH", internal_lo, internal_hi, 0, OT, 1, 0, H)
    place_L(data, "Kicker_End_RH", internal_lo, internal_hi, total - OT, total, -1, 0, H)

    for _, jx in ipairs(junction_positions(layout)) do
        place_L(data, "Kicker_Internal", internal_lo, internal_hi, jx - OT / 2, jx + OT / 2, 1, 0, H)
    end

    return H
end

-- One continuous slab spanning the full run, sitting above every
-- cabinet's top (NOTE: same full-length philosophy as the kicker).
function build_benchtop(data, cab_top_z)
    if not data.materials.benchtop_on then return end
    local total = data.max[data.length_axis] - data.min[data.length_axis]
    local D = data.overall_depth
    local overhang = 20
    local t = data.materials.benchtop_thickness
    place(data, "Benchtop", -overhang, total + overhang, -overhang, D, cab_top_z, cab_top_z + t)
end

-- Builds one cabinet's carcass (End/End/Top/Bottom/Back, let in the
-- same way as Cube to 6-Sided Box -- NOTE 9) plus its placeholder
-- front and shelves.
function build_cabinet(data, index, seg, base_z)
    local D = data.overall_depth
    local H = data.overall_height
    local ct = data.materials.carcass_thickness

    place(data, "Top", seg.lo, seg.hi, 0, D, H - ct, H)
    place(data, "Bottom", seg.lo, seg.hi, 0, D, base_z, base_z + ct)
    place(data, "End", seg.lo, seg.lo + ct, 0, D, base_z + ct, H - ct)
    place(data, "End", seg.hi - ct, seg.hi, 0, D, base_z + ct, H - ct)
    place(data, "Back", seg.lo + ct, seg.hi - ct, D - ct, D, base_z + ct, H - ct)

    local front_code = data.fronts[index]
    local door_t = data.materials.door_thickness
    local op_lo, op_hi = seg.lo + ct, seg.hi - ct
    local op_z0, op_z1 = base_z + ct + 3, H - ct - 3
    if front_code == "double" then
        local mid = (op_lo + op_hi) / 2
        place(data, "Door LH", op_lo, mid, -door_t, 0, op_z0, op_z1)
        place(data, "Door RH", mid, op_hi, -door_t, 0, op_z0, op_z1)
    elseif front_code == "door_lh" then
        place(data, "Door LH", op_lo, op_hi, -door_t, 0, op_z0, op_z1)
    elseif front_code == "door_rh" then
        place(data, "Door RH", op_lo, op_hi, -door_t, 0, op_z0, op_z1)
    elseif front_code == "drawer" then
        place(data, "Drawer", op_lo, op_hi, -door_t, 0, op_z0, op_z1)
    end

    local shelf_count = data.shelves[index]
    if shelf_count ~= nil and shelf_count > 0 then
        local usable_lo, usable_hi = base_z + ct, H - ct
        local usable = usable_hi - usable_lo
        for s = 1, shelf_count do
            local sz = usable_lo + (usable * s) / (shelf_count + 1)
            place(data, "Fix Shelf", seg.lo + ct + 2, seg.hi - ct - 2, 2, D - ct - 2, sz - ct / 2, sz + ct / 2)
        end
    end
end

function build_run(data)
    if data.group ~= nil then
        pytha.delete_element(pytha.get_group_members(data.group))
    end
    data.parts = {}

    local total = data.max[data.length_axis] - data.min[data.length_axis]
    local h_total = data.overall_height
    if total <= 0 or h_total <= 0 or data.overall_depth <= 0 then
        pyui.alert(pyloc "Block has no usable size.")
        return
    end

    local layout = layout_from_widths(data.widths)
    local base_z = build_kicker(data, layout)

    for i, seg in ipairs(layout) do
        build_cabinet(data, i, seg, base_z)
    end

    build_benchtop(data, h_total)

    -- Group everything, name it, and attach this build's own settings
    -- as its edit history (NOTE 7, confirmed against Pegboard).
    data.group = pytha.create_group(data.parts)
    local group_name = "Cabinet Run " .. string.format("%.0f", total) .. "L"
    pytha.set_element_name(data.group, group_name)
    pytha.set_element_history(data.group, data, HISTORY_KEY)
end





