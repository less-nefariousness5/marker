-- M+ Pull Planner: MDT Dungeon Data Loader
-- Loads MDT dungeon enemy data from MDT_Legacy/ Lua files using a sandboxed environment
-- Builds clone lookup tables for exact mob matching

local M = {}

-- Registry: instance_id → MDT file info
local DUNGEON_REGISTRY = {
    [2649] = { mdt_index = 115, file = "MDT_Legacy/TheWarWithin/PrioryOfTheSacredFlame" },
}

--- Get MDT file info for an instance
---@param instance_id number
---@return table|nil info {mdt_index, file}
function M.get_registry_entry(instance_id)
    return DUNGEON_REGISTRY[instance_id]
end

--- Load MDT dungeon enemy data from a Lua file
--- Returns structured data with clone lookups for exact mob matching
---@param file_path string Require-style path to the MDT dungeon file (e.g., "MDT_Legacy/TheWarWithin/PrioryOfTheSacredFlame")
---@return table|nil data Loaded dungeon data, or nil on error
---@return string|nil error Error message on failure
function M.load(file_path)
    if not file_path then
        return nil, "No file path provided"
    end

    -- Build mock MDT environment that the dungeon files expect
    -- The files do: local MDT = MDT; local L = MDT.L
    -- They write into MDT.dungeonEnemies[idx], MDT.dungeonTotalCount[idx], etc.
    local mock_L = setmetatable({}, {
        __index = function(_, key) return key end  -- L["anything"] returns the key itself
    })

    local mock_MDT = {
        dungeonEnemies = {},
        dungeonTotalCount = {},
        dungeonList = {},
        dungeonMaps = {},
        dungeonSubLevels = {},
        mapInfo = {},
        mapPOIs = {},
        zoneIdToDungeonIdx = {},
        L = mock_L,
    }

    -- Create sandboxed environment
    local env = setmetatable({
        MDT = mock_MDT,
    }, { __index = _G })

    -- Load the file via loadfile (not require) so we can set a custom environment
    -- Derive the absolute path from this script's source location
    local actual_path = nil

    local source = debug.getinfo(1, "S").source
    if source then
        -- source is "@/path/to/mdt_data.lua" — strip the @ and filename
        local base_dir = source:match("@(.*[/\\])")
        if base_dir then
            -- Normalize separators for Windows
            local sep = base_dir:match("[/\\]") or "/"
            actual_path = base_dir .. file_path:gsub("/", sep) .. ".lua"
        end
    end

    if not actual_path then
        return nil, "Could not determine base directory from debug.getinfo"
    end

    local chunk, load_err = loadfile(actual_path)
    if not chunk then
        return nil, "Failed to load MDT file: " .. tostring(load_err)
    end

    -- Set sandbox environment and execute
    setfenv(chunk, env)
    local ok, exec_err = pcall(chunk, "PullPlanner")
    if not ok then
        return nil, "Failed to execute MDT file: " .. tostring(exec_err)
    end

    -- Find the dungeon index that was populated
    local dungeon_idx = nil
    for idx, _ in pairs(mock_MDT.dungeonEnemies) do
        dungeon_idx = idx
        break
    end

    if not dungeon_idx then
        return nil, "MDT file did not populate dungeonEnemies"
    end

    local enemies = mock_MDT.dungeonEnemies[dungeon_idx]
    if not enemies then
        return nil, "No enemy data found at dungeon index " .. tostring(dungeon_idx)
    end

    -- Build structured data
    local result = {
        dungeon_index = dungeon_idx,
        total_count = nil,
        clone_lookup = {},     -- [enemy_idx][clone_idx] = {npc_id, x, y, group, sublevel}
        npc_to_clones = {},    -- [npc_id] = { {enemy_idx, clone_idx}, ... }
        unique_mobs = {},      -- clones where NPC type has exactly 1 clone (calibration anchors)
        enemy_info = {},       -- [enemy_idx] = {npc_id, name, count, clone_count}
    }

    -- Extract total count
    local tc = mock_MDT.dungeonTotalCount[dungeon_idx]
    if tc then
        result.total_count = tc.normal or tc.teeming
    end

    -- Process each enemy type
    for enemy_idx, enemy in ipairs(enemies) do
        local npc_id = enemy.id
        local name = enemy.name
        local count = enemy.count
        local clones = enemy.clones

        if npc_id and clones then
            result.clone_lookup[enemy_idx] = {}
            result.enemy_info[enemy_idx] = {
                npc_id = npc_id,
                name = name or "Unknown",
                count = count or 0,
                clone_count = 0,
            }

            if not result.npc_to_clones[npc_id] then
                result.npc_to_clones[npc_id] = {}
            end

            local clone_count = 0
            for clone_idx, clone in pairs(clones) do
                if type(clone_idx) == "number" then
                    result.clone_lookup[enemy_idx][clone_idx] = {
                        npc_id = npc_id,
                        x = clone.x or 0,
                        y = clone.y or 0,
                        group = clone.g,
                        sublevel = clone.sublevel or 1,
                        count = count or 0,
                        name = name or "Unknown",
                    }

                    table.insert(result.npc_to_clones[npc_id], {
                        enemy_idx = enemy_idx,
                        clone_idx = clone_idx,
                    })

                    clone_count = clone_count + 1
                end
            end

            result.enemy_info[enemy_idx].clone_count = clone_count
        end
    end

    -- Identify unique mobs (NPC types with exactly 1 clone = perfect calibration anchors)
    for npc_id, clones in pairs(result.npc_to_clones) do
        if #clones == 1 then
            local ref = clones[1]
            local clone_data = result.clone_lookup[ref.enemy_idx][ref.clone_idx]
            table.insert(result.unique_mobs, {
                enemy_idx = ref.enemy_idx,
                clone_idx = ref.clone_idx,
                npc_id = npc_id,
                mdt_x = clone_data.x,
                mdt_y = clone_data.y,
            })
        end
    end

    return result, nil
end

--- Make a clone key string from enemy_idx and clone_idx
---@param enemy_idx number
---@param clone_idx number
---@return string key Format: "E_C"
function M.clone_key(enemy_idx, clone_idx)
    return enemy_idx .. "_" .. clone_idx
end

return M
