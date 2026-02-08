-- M+ Pull Planner: Dungeon Data Registry (MDT-Aware)
-- Maps instance_id → route file + MDT data
-- Decodes MDT export strings and loads clone data for exact mob matching

local mdt_data_loader = require("mdt_data")
local mdt_decoder = require("mdt_decoder")

local M = {}

-- Registry: instance_id → route module path + MDT file path
local DUNGEONS = {
    [2649] = {
        route = "routes/priory_of_the_sacred_flame",
        mdt_file = "MDT_Legacy/TheWarWithin/PrioryOfTheSacredFlame",
    },
}

local loaded_cache = {}

function M.is_supported(instance_id)
    return DUNGEONS[instance_id] ~= nil
end

--- Load dungeon data with MDT clone information
--- Returns a combined object with route data, MDT data, and decoded pulls
---@param instance_id number
---@return table|nil data Combined dungeon data
function M.get_dungeon_data(instance_id)
    if not DUNGEONS[instance_id] then
        return nil
    end

    if loaded_cache[instance_id] then
        return loaded_cache[instance_id]
    end

    local entry = DUNGEONS[instance_id]

    -- Load route file (for npcs, name, total_count, mdt_export_string)
    local ok, route_data = pcall(require, entry.route)
    if not ok or not route_data then
        core.log("[PullPlanner] Failed to load route data for instance " .. tostring(instance_id) .. ": " .. tostring(route_data))
        return nil
    end

    -- Load MDT dungeon enemy data
    local mdt_loaded, mdt_err = mdt_data_loader.load(entry.mdt_file)
    if not mdt_loaded then
        core.log("[PullPlanner] Failed to load MDT data: " .. tostring(mdt_err))
        -- Fall back to route-only mode (no clone matching)
    end

    -- Decode MDT export string into pull definitions
    local pulls, dungeon_index, decode_err = nil, nil, nil
    if route_data.mdt_export_string then
        pulls, dungeon_index, decode_err = mdt_decoder.decode(route_data.mdt_export_string)
        if decode_err then
            core.log("[PullPlanner] MDT decode warning: " .. tostring(decode_err))
        end
    end

    -- Validate dungeon index from export string vs loaded MDT data
    if mdt_loaded and dungeon_index and mdt_loaded.dungeon_index
        and dungeon_index ~= mdt_loaded.dungeon_index then
        core.log(string.format(
            "[PullPlanner] MDT dungeon mismatch: export=%s, data=%s. Disabling clone-based pull rendering.",
            tostring(dungeon_index),
            tostring(mdt_loaded.dungeon_index)
        ))
        pulls = nil
        mdt_loaded = nil
    end

    -- Build combined dungeon object
    local result = {
        instance_id = route_data.instance_id,
        map_id = route_data.map_id,
        name = route_data.name,
        total_count = route_data.total_count,
        npcs = route_data.npcs,
        -- MDT-specific data
        mdt = mdt_loaded,           -- clone_lookup, npc_to_clones, unique_mobs, enemy_info
        pulls = pulls,              -- [pullIdx] = { {enemy_idx, clone_idx}, ... }
        mdt_dungeon_index = dungeon_index,
        transform = route_data.transform, -- pre-computed affine coefficients (nil if not yet captured)
    }

    loaded_cache[instance_id] = result
    return result
end

function M.clear_cache()
    loaded_cache = {}
end

--- Log a small preview of clone refs for a pull (debug)
---@param pulls table
---@param mdt table
---@param pull_idx number
---@param max_entries number|nil
function M.log_pull_preview(pulls, mdt, pull_idx, max_entries)
    if not pulls or not mdt then return end
    local refs = pulls[pull_idx]
    if not refs then
        core.log("[PullPlanner] Pull " .. tostring(pull_idx) .. " preview: no refs")
        return
    end
    local total = #refs
    local limit = max_entries or 8
    core.log(string.format("[PullPlanner] Pull %d preview: %d clones", pull_idx, total))
    for i = 1, math.min(total, limit) do
        local ref = refs[i]
        local info = mdt.enemy_info and mdt.enemy_info[ref.enemy_idx]
        local name = info and info.name or "Unknown"
        local npc_id = info and info.npc_id or "?"
        core.log(string.format(
            "[PullPlanner]  #%d enemy=%s clone=%s npc=%s name=%s",
            i, tostring(ref.enemy_idx), tostring(ref.clone_idx), tostring(npc_id), tostring(name)
        ))
    end
    if total > limit then
        core.log("[PullPlanner]  ...")
    end
end

return M
