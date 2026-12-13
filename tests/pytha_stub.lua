-- Minimal stand-in for PYTHA's Lua globals so plugin geometry/dialog code
-- can run under plain Lua 5.3/5.4 outside PYTHA. It records what the plugin
-- creates; it does NOT model real PYTHA behaviour beyond that.
-- Usage:  local stub = dofile("tests/pytha_stub.lua"); dofile(plugin_path)
local S = { created = {}, deleted = {}, alerts = {}, histories = {}, store = {} }
local next_id = 1
local function new(t) t.id = next_id; next_id = next_id + 1; return t end

pyloc = function(s) return s end

pyui = {
    alert = function(msg) table.insert(S.alerts, msg) end,
    format_length = function(v) return tostring(v) end,
    parse_length = function(s) return tonumber(s) end,
    run_modal_dialog = function(fn, data) end, -- dialog not driven; use S.mock_dialog()
}

pyio = {
    load_values = function(k) return S.store[k] end,
    save_values = function(k, v) S.store[k] = v end,
}

pyux = {
    select_part = function() return S.next_selection end, -- set S.next_selection = { block }
    select_coordinate = function() return S.next_coordinate end,
}

pytha = {
    create_block = function(l, w, h, o)
        local p = new({ kind = "block", l = l, w = w, h = h, origin = o })
        table.insert(S.created, p); return p
    end,
    set_element_name = function(e, n) e.name = n end,
    set_element_material = function() end,
    get_element_material = function() return nil end,
    get_element_bounding_box = function(e) return e.bbox end,
    delete_element = function(e)
        if e == nil then return end
        if e[1] ~= nil then for _, x in ipairs(e) do table.insert(S.deleted, x) end
        else table.insert(S.deleted, e) end
    end,
    create_group = function(els) return new({ kind = "group", members = els }) end,
    get_group_members = function(g) return g.members end,
    set_element_history = function(e, d, k) S.histories[k] = S.histories[k] or {}; S.histories[k][e] = d end,
    get_element_history = function(e, k) return S.histories[k] and S.histories[k][e] end,
    create_polygon_ex = function(loops) return { kind = "face", loops = loops } end,
    create_profile = function(face, t)
        local p = new({ kind = "profile", l = 1, w = 1, h = 1, origin = { 0, 0, 0 } })
        table.insert(S.created, p); return { p }
    end,
}

-- Overlap volume test between two created blocks (touching faces are fine).
function S.overlap(a, b)
    local function span(o, d, i) return o[i], o[i] + d end
    local ax0, ax1 = span(a.origin, a.l, 1); local bx0, bx1 = span(b.origin, b.l, 1)
    local ay0, ay1 = span(a.origin, a.w, 2); local by0, by1 = span(b.origin, b.w, 2)
    local az0, az1 = span(a.origin, a.h, 3); local bz0, bz1 = span(b.origin, b.h, 3)
    local ox = math.min(ax1, bx1) - math.max(ax0, bx0)
    local oy = math.min(ay1, by1) - math.max(ay0, by0)
    local oz = math.min(az1, bz1) - math.max(az0, bz0)
    return ox > 1e-6 and oy > 1e-6 and oz > 1e-6
end

-- Returns a list of problems (degenerate parts, collisions) among blocks.
function S.check(parts)
    local bad = {}
    for i, a in ipairs(parts) do
        if a.kind == "block" then
            if a.l <= 0 or a.w <= 0 or a.h <= 0 then table.insert(bad, "degenerate " .. tostring(a.name)) end
            for j = i + 1, #parts do
                local b = parts[j]
                if b.kind == "block" and S.overlap(a, b) then
                    table.insert(bad, "collision " .. tostring(a.name) .. " <-> " .. tostring(b.name))
                end
            end
        end
    end
    return bad
end

-- A dialog object that accepts every pyui control call used so far and
-- logs it, so a plugin's dialog function can be run end to end.
function S.mock_dialog()
    local log = {}
    local function ctrl(kind)
        local c = { kind = kind, enabled = true }
        function c:set_control_checked(v) self.checked = v end
        function c:set_control_text(v) self.text = v end
        function c:set_on_change_handler(f) self.on_change = f end
        function c:set_on_click_handler(f) self.on_click = f end
        function c:enable_control() self.enabled = true end
        function c:disable_control() self.enabled = false end
        return c
    end
    local d = { log = log }
    setmetatable(d, { __index = function(_, method)
        return function(_, col, text)
            table.insert(log, method .. " " .. tostring(type(col) == "table" and (col[1] .. "-" .. col[2]) or col) .. " " .. tostring(text))
            return ctrl(method)
        end
    end })
    return d
end

return S
