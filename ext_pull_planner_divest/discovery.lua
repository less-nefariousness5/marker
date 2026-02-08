-- M+ Pull Planner: Discovery Mode
-- Scans world for NPCs and exports route template data

local vec3 = require("common/geometry/vector_3")
local color = require("common/color")
local vec2 = require("common/geometry/vector_2")

local M = {}

-- State
local scanned_mobs = {}      -- [string_key] = { npc_id, name, position }
local npc_registry = {}      -- [npc_id] = { name = "", positions = { vec3, ... } }
local auto_packs = {}        -- [pack_idx] = { center = vec3, radius = N, members = { {npc_id, count} } }
local last_scan_time = 0
local instance_id = 0
local map_id = 0
local instance_name = ""
local scan_count = 0

local CLUSTER_DISTANCE = 15  -- yards, mobs within this distance = same pack

local function get_npc_id_safe(obj)
    local ok, val = pcall(function() return obj:get_npc_id() end)
    return ok and val or nil
end

local function get_name_safe(obj)
    local ok, val = pcall(function() return obj:get_name() end)
    return ok and val or ""
end

local function get_pos_safe(obj)
    local ok, val = pcall(function() return obj:get_position() end)
    return ok and val or nil
end

local function is_valid_mob(obj)
    local ok, result = pcall(function()
        if not obj:is_valid() then return false end
        if not obj:is_unit() then return false end
        if obj:is_player() then return false end
        if obj:is_pet() then return false end
        if obj:is_minion() then return false end
        if obj:is_dead() then return false end
        return true
    end)
    return ok and result
end

-- Check if a position is near any existing entry for the same NPC ID
-- 30yd threshold covers large patrols while still separating distinct mobs of the same type in different packs
local DEDUP_DISTANCE = 30.0
local DEDUP_DISTANCE_SQ = DEDUP_DISTANCE * DEDUP_DISTANCE

local function is_near_existing(npc_id, px, py, pz)
    local reg = npc_registry[npc_id]
    if not reg then return false end
    for _, p in ipairs(reg.positions) do
        local dx = px - p.x
        local dy = py - p.y
        local dz = pz - p.z
        if (dx * dx + dy * dy + dz * dz) < DEDUP_DISTANCE_SQ then
            return true
        end
    end
    return false
end

function M.scan(menu)
    local now = core.time()
    local interval = 0.5
    local scan_slider = menu.get("pp_scan_interval")
    if scan_slider then
        local ok, val = pcall(function() return scan_slider:get() end)
        if ok and val then interval = val / 1000.0 end
    end

    if now - last_scan_time < interval then return end
    last_scan_time = now

    -- Cache dungeon info
    instance_id = core.get_instance_id()
    map_id = core.get_map_id()
    instance_name = core.get_instance_name() or "Unknown"

    local objects = core.object_manager.get_visible_objects()
    if not objects then return end

    scan_count = scan_count + 1

    for _, obj in ipairs(objects) do
        if is_valid_mob(obj) then
            local npc_id = get_npc_id_safe(obj)
            local name = get_name_safe(obj)
            local pos = get_pos_safe(obj)

            if npc_id and npc_id > 0 and pos then
                -- Skip if we already have this NPC within 3 yards
                if not is_near_existing(npc_id, pos.x, pos.y, pos.z) then
                    local entry_num = npc_registry[npc_id] and #npc_registry[npc_id].positions or 0
                    local key = string.format("%d_%d_%d", npc_id, scan_count, entry_num + 1)

                    scanned_mobs[key] = {
                        npc_id = npc_id,
                        name = name,
                        position = { x = pos.x, y = pos.y, z = pos.z },
                    }

                    -- Update NPC registry
                    if not npc_registry[npc_id] then
                        npc_registry[npc_id] = { name = name, positions = {} }
                    end
                    table.insert(npc_registry[npc_id].positions, { x = pos.x, y = pos.y, z = pos.z })
                end
            end
        end
    end
end

local function cluster_mobs()
    -- Collect all mob positions with NPC IDs
    local points = {}
    for _, data in pairs(scanned_mobs) do
        table.insert(points, {
            npc_id = data.npc_id,
            pos = vec3.new(data.position.x, data.position.y, data.position.z),
            assigned = false
        })
    end

    auto_packs = {}
    local pack_idx = 0

    for i, p in ipairs(points) do
        if not p.assigned then
            pack_idx = pack_idx + 1
            local cluster = { p }
            p.assigned = true

            -- Find all nearby unassigned points
            for j = i + 1, #points do
                if not points[j].assigned then
                    local close_to_any = false
                    for _, cp in ipairs(cluster) do
                        if cp.pos:dist_to(points[j].pos) < CLUSTER_DISTANCE then
                            close_to_any = true
                            break
                        end
                    end
                    if close_to_any then
                        points[j].assigned = true
                        table.insert(cluster, points[j])
                    end
                end
            end

            -- Compute center
            local cx, cy, cz = 0, 0, 0
            for _, cp in ipairs(cluster) do
                cx = cx + cp.pos.x
                cy = cy + cp.pos.y
                cz = cz + cp.pos.z
            end
            cx = cx / #cluster
            cy = cy / #cluster
            cz = cz / #cluster

            -- Compute radius
            local center = vec3.new(cx, cy, cz)
            local max_dist = 0
            for _, cp in ipairs(cluster) do
                local d = center:dist_to(cp.pos)
                if d > max_dist then max_dist = d end
            end

            -- Count mobs per NPC ID
            local npc_counts = {}
            for _, cp in ipairs(cluster) do
                npc_counts[cp.npc_id] = (npc_counts[cp.npc_id] or 0) + 1
            end

            local mobs = {}
            for npc_id, count in pairs(npc_counts) do
                table.insert(mobs, { npc_id = npc_id, count_expected = count })
            end

            auto_packs[pack_idx] = {
                center = center,
                radius = math.max(max_dist + 3, 8),
                mobs = mobs,
            }
        end
    end
end

function M.export(menu)
    -- Count what we have first
    local sorted_npcs = {}
    for npc_id, _ in pairs(npc_registry) do
        table.insert(sorted_npcs, npc_id)
    end
    table.sort(sorted_npcs)

    local total_mobs = 0
    for _ in pairs(scanned_mobs) do total_mobs = total_mobs + 1 end

    if total_mobs == 0 then
        core.log("[PullPlanner] ERROR: No mobs scanned! Nothing to export.")
        core.log("[PullPlanner] Make sure discovery mode checkbox is enabled and you walked near mobs.")
        return
    end

    cluster_mobs()

    core.log("[PullPlanner] Building export with " .. #sorted_npcs .. " NPCs, " .. total_mobs .. " mobs, " .. #auto_packs .. " packs...")

    local lines = {}
    table.insert(lines, "-- Discovery Export: " .. instance_name)
    table.insert(lines, "-- Instance ID: " .. tostring(instance_id) .. " | Map ID: " .. tostring(map_id))
    table.insert(lines, "-- NOTE: count values must be filled manually from keystone.guru/wowhead")
    table.insert(lines, "")
    table.insert(lines, "local D = {}")
    table.insert(lines, "")
    table.insert(lines, "D.instance_id = " .. tostring(instance_id))
    table.insert(lines, "D.map_id = " .. tostring(map_id))
    table.insert(lines, 'D.name = "' .. instance_name .. '"')
    table.insert(lines, "D.total_count = 0  -- FILL FROM KEYSTONE.GURU")
    table.insert(lines, "")
    table.insert(lines, "D.npcs = {")

    for _, npc_id in ipairs(sorted_npcs) do
        local info = npc_registry[npc_id]
        table.insert(lines, string.format('    [%d] = { name = "%s", count = 0 },', npc_id, info.name))
    end
    table.insert(lines, "}")
    table.insert(lines, "")

    table.insert(lines, "D.packs = {")
    for idx, pack in ipairs(auto_packs) do
        table.insert(lines, string.format("    [%d] = {", idx))
        table.insert(lines, string.format("        center = { x = %.1f, y = %.1f, z = %.1f },", pack.center.x, pack.center.y, pack.center.z))
        table.insert(lines, string.format("        radius = %d,", math.ceil(pack.radius)))
        table.insert(lines, "        mobs = {")
        for _, mob in ipairs(pack.mobs) do
            local name = npc_registry[mob.npc_id] and npc_registry[mob.npc_id].name or "Unknown"
            table.insert(lines, string.format("            { npc_id = %d, count_expected = %d }, -- %s", mob.npc_id, mob.count_expected, name))
        end
        table.insert(lines, "        },")
        table.insert(lines, "    },")
    end
    table.insert(lines, "}")
    table.insert(lines, "")

    table.insert(lines, "D.route = {")
    table.insert(lines, "    -- FILL: Order packs into pulls")
    for idx, _ in ipairs(auto_packs) do
        table.insert(lines, string.format('    -- [%d] = { packs = { %d }, note = "" },', idx, idx))
    end
    table.insert(lines, "}")
    table.insert(lines, "")
    table.insert(lines, "return D")

    local content = table.concat(lines, "\n")

    -- Write to data file
    local filename = "pull_planner_export_" .. tostring(instance_id) .. ".lua"

    local create_ok, create_err = pcall(function()
        core.create_data_file(filename)
    end)
    if not create_ok then
        core.log("[PullPlanner] ERROR creating file: " .. tostring(create_err))
        return
    end

    local write_ok, write_err = pcall(function()
        core.write_data_file(filename, content)
    end)
    if not write_ok then
        core.log("[PullPlanner] ERROR writing file: " .. tostring(write_err))
        return
    end

    core.log("[PullPlanner] SUCCESS: Exported to scripts_data/" .. filename)
    core.log("[PullPlanner] Found " .. #sorted_npcs .. " unique NPC IDs, " .. #auto_packs .. " auto-detected packs")
end

function M.render_hud()
    local total_mobs = 0
    for _, _ in pairs(scanned_mobs) do
        total_mobs = total_mobs + 1
    end

    local unique_npcs = 0
    for _, _ in pairs(npc_registry) do
        unique_npcs = unique_npcs + 1
    end

    local text_lines = {
        "[DISCOVERY MODE]",
        string.format("Instance: %s (%d)", instance_name, instance_id),
        string.format("Map ID: %d", map_id),
        string.format("Unique NPCs: %d", unique_npcs),
        string.format("Total Mobs: %d", total_mobs),
        string.format("Scans: %d", scan_count),
        "Press export keybind to save",
    }

    local screen = core.graphics.get_screen_size()
    local x = 10
    local y = (screen and screen.y or 1080) / 2

    local bg_color = color.new(0, 0, 0, 180)
    local text_color = color.new(0, 255, 200, 255)

    local line_height = 18
    local pad = 6
    local max_width = 280

    core.graphics.rect_2d_filled(vec2.new(x - pad, y - pad), max_width + pad * 2, #text_lines * line_height + pad * 2, bg_color, 4)

    for i, line in ipairs(text_lines) do
        core.graphics.text_2d(line, vec2.new(x, y + (i - 1) * line_height), 14, text_color, false, 0)
    end
end

function M.render_mob_labels()
    local text_color = color.new(0, 255, 200, 255)
    local objects = core.object_manager.get_visible_objects()
    if not objects then return end

    for _, obj in ipairs(objects) do
        local ok = pcall(function()
            if not obj:is_valid() or not obj:is_unit() or obj:is_player() then return end
            if obj:is_dead() then return end

            local npc_id = obj:get_npc_id()
            local pos = obj:get_position()
            if not npc_id or npc_id <= 0 or not pos then return end

            -- Show label if this NPC type has been registered
            local reg = npc_registry[npc_id]
            if reg then
                local label = string.format("%s [%d]", reg.name, npc_id)
                local above = vec3.new(pos.x, pos.y, pos.z + 2.5)
                core.graphics.text_3d(label, above, 12, text_color, true, 0)
            end
        end)
    end
end

function M.reset()
    scanned_mobs = {}
    npc_registry = {}
    auto_packs = {}
    last_scan_time = 0
    scan_count = 0
end

function M.get_stats()
    local total = 0
    for _ in pairs(scanned_mobs) do total = total + 1 end
    local npcs = 0
    for _ in pairs(npc_registry) do npcs = npcs + 1 end
    return { total_mobs = total, unique_npcs = npcs, pack_count = #auto_packs }
end

return M
