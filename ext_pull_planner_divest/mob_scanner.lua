-- M+ Pull Planner: Mob Scanner (Clone-Based)
-- Matches in-game mobs to exact MDT clone instances using NPC ID + predicted position
-- Each world mob maps to exactly one (enemy_idx, clone_idx) from the MDT data

local vec3 = require("common/geometry/vector_3")
local coord_transform = require("coord_transform")
local mdt_data = require("mdt_data")

local M = {}

-- State
local clone_to_obj = {}      -- ["E_C"] = game_object
local obj_to_clone = {}      -- [game_object] = {enemy_idx, clone_idx, npc_id, clone_key}
local dead_clones = {}       -- ["E_C"] = true
local predicted_pos = {}     -- ["E_C"] = vec3 (from transform)
local all_living_refs = {}   -- set of currently visible valid mob refs

local pull_clones = {}       -- [pull_idx] = { "E_C", ... } prebuilt from decoded pulls
local clone_in_route = {}    -- ["E_C"] = true, only clones that appear in any pull
local pull_clone_sets = {}   -- [pull_idx] = { ["E_C"]=true, ... }
local pull_refs_by_npc = {}  -- [pull_idx][npc_id] = { {enemy_idx, clone_idx, key}, ... }
local pull_npc_sets = {}     -- [pull_idx][npc_id] = true
local mdt = nil              -- loaded MDT data (from mdt_data.load)
local dungeon_npcs = nil     -- NPC registry from route file

local last_scan_time = 0
local ambiguous_objs = {}    -- objects that need re-evaluation after calibration
local unmatched_dead = {}    -- [game_object] = true
local active_pull_index = nil

local function get_npc_id_safe(obj)
    local ok, val = pcall(function() return obj:get_npc_id() end)
    return ok and val or nil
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

        local npc_id = obj:get_npc_id()
        if not npc_id or npc_id <= 0 then return false end
        if not dungeon_npcs or not dungeon_npcs[npc_id] then return false end

        return true
    end)
    return ok and result
end

local function is_alive(obj)
    local ok, val = pcall(function()
        return obj:is_valid() and not obj:is_dead()
    end)
    return ok and val
end

-- Max distance (yards) for a mob-to-clone match to be valid
-- Prevents matching mobs in the wrong group when groups are near each other
local MAX_MATCH_DISTANCE = 30
local MAX_TRANSFORM_ERROR = 60

local last_transform_reset_time = 0

local function reset_matches()
    clone_to_obj = {}
    obj_to_clone = {}
    dead_clones = {}
    predicted_pos = {}
    all_living_refs = {}
    last_scan_time = 0
    ambiguous_objs = {}
    unmatched_dead = {}
end

local function get_single_unmatched_clone_for_pull(pull_idx, npc_id)
    if not pull_idx or not pull_refs_by_npc[pull_idx] then return nil end
    local refs = pull_refs_by_npc[pull_idx][npc_id]
    if not refs then return nil end
    local candidate = nil
    for _, ref in ipairs(refs) do
        if not dead_clones[ref.key] and not clone_to_obj[ref.key] then
            if candidate then
                return nil
            end
            candidate = ref
        end
    end
    return candidate
end

--- Get unmatched route clones for an NPC type with their predicted positions
local function get_unmatched_route_clones(npc_id)
    if not mdt or not mdt.npc_to_clones[npc_id] then return {} end

    local result = {}
    for _, ref in ipairs(mdt.npc_to_clones[npc_id]) do
        local key = mdt_data.clone_key(ref.enemy_idx, ref.clone_idx)
        if clone_in_route[key] and not clone_to_obj[key] and not dead_clones[key] then
            table.insert(result, {
                enemy_idx = ref.enemy_idx,
                clone_idx = ref.clone_idx,
                key = key,
                pred = predicted_pos[key],
            })
        end
    end
    return result
end

--- Batch-match a group of mobs to route clones by closest distance pairs
--- This prevents processing-order from causing wrong assignments
local function batch_match_npc(npc_id, mobs)
    local clones = get_unmatched_route_clones(npc_id)
    if #clones == 0 then return end
    local total_clones = mdt.npc_to_clones[npc_id] and #mdt.npc_to_clones[npc_id] or 0

    -- Single route clone for this NPC — guaranteed match to nearest mob
    if #clones == 1 and total_clones <= 1 and not clones[1].pred then
        local c = clones[1]
        local mob = mobs[1]
        clone_to_obj[c.key] = mob.obj
        obj_to_clone[mob.obj] = {
            enemy_idx = c.enemy_idx,
            clone_idx = c.clone_idx,
            npc_id = npc_id,
            clone_key = c.key,
        }
        return
    end

    -- Need predicted positions for distance-based matching
    if not coord_transform.is_calibrated() then
        -- Pre-calibration: only match if exactly 1 unmatched route clone
        if #clones == 1 and total_clones <= 1 then
            local c = clones[1]
            local mob = mobs[1]
            clone_to_obj[c.key] = mob.obj
            obj_to_clone[mob.obj] = {
                enemy_idx = c.enemy_idx,
                clone_idx = c.clone_idx,
                npc_id = npc_id,
                clone_key = c.key,
            }
        end
        return
    end

    -- Build all (mob, clone, distance) pairs
    local pairs_list = {}
    for mi, mob in ipairs(mobs) do
        for ci, clone in ipairs(clones) do
            if clone.pred then
                local dist = mob.pos:dist_to(clone.pred)
                if dist <= MAX_MATCH_DISTANCE then
                    table.insert(pairs_list, { mi = mi, ci = ci, dist = dist })
                end
            end
        end
    end

    -- Sort by distance — closest pairs first
    table.sort(pairs_list, function(a, b) return a.dist < b.dist end)

    -- Greedy assignment: assign closest pairs, skip already-matched
    local mob_used = {}
    local clone_used = {}

    for _, pair in ipairs(pairs_list) do
        if not mob_used[pair.mi] and not clone_used[pair.ci] then
            local mob = mobs[pair.mi]
            local clone = clones[pair.ci]

            clone_to_obj[clone.key] = mob.obj
            obj_to_clone[mob.obj] = {
                enemy_idx = clone.enemy_idx,
                clone_idx = clone.clone_idx,
                npc_id = npc_id,
                clone_key = clone.key,
            }

            mob_used[pair.mi] = true
            clone_used[pair.ci] = true
        end
    end
end

--- Compute predicted world positions for all clones using the coordinate transform
local function compute_predicted_positions()
    if not mdt or not coord_transform.is_calibrated() then return end

    for enemy_idx, clones in pairs(mdt.clone_lookup) do
        for clone_idx, clone_data in pairs(clones) do
            local key = mdt_data.clone_key(enemy_idx, clone_idx)
            if not predicted_pos[key] then
                local wx, wy, wz = coord_transform.to_world(clone_data.x, clone_data.y)
                predicted_pos[key] = vec3.new(wx, wy, wz)
            end
        end
    end
end

--- Re-evaluate ambiguous matches after calibration becomes available
local function reevaluate_ambiguous()
    if not coord_transform.is_calibrated() then return end

    -- Recompute all predicted positions first
    compute_predicted_positions()

    -- Collect ambiguous objects grouped by NPC type, clear their matches
    local by_npc = {}  -- [npc_id] = { {obj=, pos=}, ... }
    for obj, info in pairs(obj_to_clone) do
        local npc_id = info.npc_id
        if mdt.npc_to_clones[npc_id] and #mdt.npc_to_clones[npc_id] > 1 then
            -- Clear match
            clone_to_obj[info.clone_key] = nil
            obj_to_clone[obj] = nil

            if is_alive(obj) then
                local pos = get_pos_safe(obj)
                if pos then
                    if not by_npc[npc_id] then by_npc[npc_id] = {} end
                    table.insert(by_npc[npc_id], { obj = obj, pos = pos })
                end
            end
        end
    end

    -- Re-match using batch assignment with predicted positions
    for npc_id, mobs in pairs(by_npc) do
        batch_match_npc(npc_id, mobs)
    end
end

--- Set up pull data from decoded MDT string and loaded MDT data
---@param pulls table Decoded pulls: [pullIdx] = { {enemy_idx, clone_idx}, ... }
---@param loaded_mdt table Loaded MDT data from mdt_data.load()
---@param npcs table NPC registry from route file
function M.set_pull_data(pulls, loaded_mdt, npcs)
    mdt = loaded_mdt
    dungeon_npcs = npcs

    -- Build pull_clones lookup and clone_in_route set
    pull_clones = {}
    clone_in_route = {}
    pull_clone_sets = {}
    pull_refs_by_npc = {}
    pull_npc_sets = {}
    unmatched_dead = {}
    if pulls then
        for pull_idx, clone_refs in pairs(pulls) do
            pull_clones[pull_idx] = {}
            pull_clone_sets[pull_idx] = {}
            pull_refs_by_npc[pull_idx] = {}
            pull_npc_sets[pull_idx] = {}
            for _, ref in ipairs(clone_refs) do
                local key = mdt_data.clone_key(ref.enemy_idx, ref.clone_idx)
                table.insert(pull_clones[pull_idx], key)
                clone_in_route[key] = true
                pull_clone_sets[pull_idx][key] = true
                if mdt and mdt.enemy_info and mdt.enemy_info[ref.enemy_idx] then
                    local npc_id = mdt.enemy_info[ref.enemy_idx].npc_id
                    if npc_id then
                        if not pull_refs_by_npc[pull_idx][npc_id] then
                            pull_refs_by_npc[pull_idx][npc_id] = {}
                        end
                        table.insert(pull_refs_by_npc[pull_idx][npc_id], {
                            enemy_idx = ref.enemy_idx,
                            clone_idx = ref.clone_idx,
                            key = key,
                        })
                        pull_npc_sets[pull_idx][npc_id] = true
                    end
                end
            end
        end
    end

    -- If transform is already calibrated (pre-computed), compute predicted positions immediately
    if coord_transform.is_calibrated() then
        compute_predicted_positions()
    end
end

function M.set_active_pull_index(index)
    active_pull_index = index
end

--- Main scan function — called every tick from the update loop
function M.scan(dungeon, menu)
    if not mdt or not dungeon_npcs then return end

    local now = core.time()
    local interval = 0.5
    local scan_slider = menu.get("pp_scan_interval")
    if scan_slider then
        local ok, val = pcall(function() return scan_slider:get() end)
        if ok and val then interval = val / 1000.0 end
    end

    if now - last_scan_time < interval then return end
    last_scan_time = now

    local objects = core.object_manager.get_visible_objects()
    if not objects then return end

    local was_calibrated = coord_transform.is_calibrated()

    -- Build current visible set and collect unmatched mobs by NPC type
    local current_visible = {}
    local unmatched_by_npc = {}  -- [npc_id] = { {obj=, pos=}, ... }

    for _, obj in ipairs(objects) do
        if is_valid_mob(obj) then
            if is_alive(obj) then
                current_visible[obj] = true

                if not obj_to_clone[obj] then
                    local npc_id = get_npc_id_safe(obj)
                    local pos = get_pos_safe(obj)

                    if npc_id then
                        -- If current pull has exactly one unmatched clone for this NPC, match it directly
                        if active_pull_index then
                            local ref = get_single_unmatched_clone_for_pull(active_pull_index, npc_id)
                            if ref then
                                clone_to_obj[ref.key] = obj
                                obj_to_clone[obj] = {
                                    enemy_idx = ref.enemy_idx,
                                    clone_idx = ref.clone_idx,
                                    npc_id = npc_id,
                                    clone_key = ref.key,
                                }
                            end
                        end

                        if not obj_to_clone[obj] then
                            -- Calibration: unique mobs (1 clone for this NPC) feed the transform
                            -- regardless of whether they're in the route
                            if pos and not coord_transform.is_calibrated()
                                and mdt.npc_to_clones[npc_id] and #mdt.npc_to_clones[npc_id] == 1 then
                                local uref = mdt.npc_to_clones[npc_id][1]
                                local clone_data = mdt.clone_lookup[uref.enemy_idx]
                                    and mdt.clone_lookup[uref.enemy_idx][uref.clone_idx]
                                if clone_data then
                                    coord_transform.add_point(clone_data.x, clone_data.y, pos.x, pos.y, pos.z)
                                end
                            end

                            -- Detect invalid transform by comparing unique mob positions
                            if pos and coord_transform.is_calibrated()
                                and mdt.npc_to_clones[npc_id] and #mdt.npc_to_clones[npc_id] == 1 then
                                local uref = mdt.npc_to_clones[npc_id][1]
                                local clone_data = mdt.clone_lookup[uref.enemy_idx]
                                    and mdt.clone_lookup[uref.enemy_idx][uref.clone_idx]
                                if clone_data then
                                    local wx, wy, wz = coord_transform.to_world(clone_data.x, clone_data.y)
                                    local pred = vec3.new(wx, wy, wz)
                                    if pos:dist_to(pred) > MAX_TRANSFORM_ERROR
                                        and now - last_transform_reset_time > 10 then
                                        last_transform_reset_time = now
                                        core.log("[PullPlanner] Transform mismatch detected; resetting calibration")
                                        reset_matches()
                                        coord_transform.reset()
                                        return
                                    end
                                end
                            end

                            -- Collect for batch matching
                            if pos then
                                if not unmatched_by_npc[npc_id] then
                                    unmatched_by_npc[npc_id] = {}
                                end
                                table.insert(unmatched_by_npc[npc_id], { obj = obj, pos = pos })
                            end
                        end
                    end
                end
            else
                -- Dead mob — mark its clone as dead
                local info = obj_to_clone[obj]
                if info and not dead_clones[info.clone_key] then
                    dead_clones[info.clone_key] = true
                elseif active_pull_index and not unmatched_dead[obj] then
                    local npc_id = get_npc_id_safe(obj)
                    if npc_id then
                        local ref = get_single_unmatched_clone_for_pull(active_pull_index, npc_id)
                        if ref then
                            dead_clones[ref.key] = true
                            unmatched_dead[obj] = true
                        end
                    end
                end
            end
        end
    end

    -- Batch match: for each NPC type, assign mobs to clones by closest distance
    for npc_id, mobs in pairs(unmatched_by_npc) do
        batch_match_npc(npc_id, mobs)
    end

    -- Kill detection: previously matched mob no longer visible = dead
    for obj, info in pairs(obj_to_clone) do
        if not dead_clones[info.clone_key] and not current_visible[obj] then
            if not is_alive(obj) then
                dead_clones[info.clone_key] = true
            end
        end
    end

    -- Update living refs
    all_living_refs = current_visible

    -- If transform just became calibrated, compute positions and re-evaluate
    if coord_transform.is_calibrated() and not was_calibrated then
        compute_predicted_positions()
        reevaluate_ambiguous()
    end
end

--- Get living game objects for a specific pull
---@param pull_idx number
---@return table objects List of living game_object references
function M.get_living_mobs_for_pull(pull_idx)
    local keys = pull_clones[pull_idx]
    if not keys then return {} end

    local result = {}
    for _, key in ipairs(keys) do
        local obj = clone_to_obj[key]
        if obj and not dead_clones[key] and is_alive(obj) then
            table.insert(result, obj)
        end
    end
    return result
end

--- Get centroid position for a pull (from living mobs or predicted positions)
---@param pull_idx number
---@param dungeon table (unused, kept for API compatibility)
---@return userdata|nil vec3 centroid position
function M.get_centroid_for_pull(pull_idx, dungeon)
    local keys = pull_clones[pull_idx]
    if not keys then return nil end

    local cx, cy, cz = 0, 0, 0
    local count = 0

    -- First try living mob positions
    for _, key in ipairs(keys) do
        if not dead_clones[key] then
            local obj = clone_to_obj[key]
            if obj then
                local pos = get_pos_safe(obj)
                if pos then
                    cx = cx + pos.x
                    cy = cy + pos.y
                    cz = cz + pos.z
                    count = count + 1
                end
            end
        end
    end

    -- Fall back to visible mobs that match pull NPCs (when clones not matched yet)
    if count == 0 and pull_npc_sets[pull_idx] then
        local player = core.object_manager.get_local_player()
        local player_pos = nil
        if player then
            pcall(function() player_pos = player:get_position() end)
        end
        for obj, _ in pairs(all_living_refs) do
            local npc_id = get_npc_id_safe(obj)
            if npc_id and pull_npc_sets[pull_idx][npc_id] then
                local pos = get_pos_safe(obj)
                if pos then
                    if not player_pos or player_pos:dist_to(pos) < 60 then
                        cx = cx + pos.x
                        cy = cy + pos.y
                        cz = cz + pos.z
                        count = count + 1
                    end
                end
            end
        end
    end

    -- Fall back to predicted positions
    if count == 0 then
        for _, key in ipairs(keys) do
            if not dead_clones[key] then
                local pred = predicted_pos[key]
                if pred then
                    cx = cx + pred.x
                    cy = cy + pred.y
                    cz = cz + pred.z
                    count = count + 1
                end
            end
        end
    end

    if count == 0 then return nil end
    return vec3.new(cx / count, cy / count, cz / count)
end

--- Get pull completion (killed / total clones)
---@param pull_idx number
---@return number killed, number total
function M.get_pull_completion(pull_idx)
    local keys = pull_clones[pull_idx]
    if not keys then return 0, 0 end

    local killed = 0
    local total = #keys
    for _, key in ipairs(keys) do
        if dead_clones[key] then
            killed = killed + 1
        end
    end
    return killed, total
end

--- Get enemy forces killed for a specific pull
---@param pull_idx number
---@return number forces Total enemy forces value of killed clones in this pull
function M.get_pull_forces_killed(pull_idx)
    local keys = pull_clones[pull_idx]
    if not keys then return 0 end

    local forces = 0
    for _, key in ipairs(keys) do
        if dead_clones[key] then
            -- Parse enemy_idx from clone key
            local ei = tonumber(key:match("^(%d+)_"))
            local ci = tonumber(key:match("_(%d+)$"))
            if ei and ci and mdt and mdt.clone_lookup[ei] and mdt.clone_lookup[ei][ci] then
                forces = forces + (mdt.clone_lookup[ei][ci].count or 0)
            end
        end
    end
    return forces
end

--- Get total enemy forces killed across all pulls
---@return number killed_forces
function M.get_total_forces_killed()
    local total = 0
    for key, _ in pairs(dead_clones) do
        local ei = tonumber(key:match("^(%d+)_"))
        local ci = tonumber(key:match("_(%d+)$"))
        if ei and ci and mdt and mdt.clone_lookup[ei] and mdt.clone_lookup[ei][ci] then
            total = total + (mdt.clone_lookup[ei][ci].count or 0)
        end
    end
    return total
end

--- Check if coordinate transform is calibrated
---@return boolean
function M.is_calibrated()
    return coord_transform.is_calibrated()
end

--- Get calibration point count
---@return number
function M.get_calibration_count()
    return coord_transform.get_point_count()
end

--- Get all living refs (for compatibility)
function M.get_all_living_refs()
    return all_living_refs
end

--- Get the total number of pulls
---@return number
function M.get_total_pulls()
    local max_idx = 0
    for idx, _ in pairs(pull_clones) do
        if idx > max_idx then max_idx = idx end
    end
    return max_idx
end

--- Reset all state (call on dungeon change)
function M.reset()
    clone_to_obj = {}
    obj_to_clone = {}
    dead_clones = {}
    predicted_pos = {}
    all_living_refs = {}
    pull_clones = {}
    clone_in_route = {}
    mdt = nil
    dungeon_npcs = nil
    last_scan_time = 0
    ambiguous_objs = {}
    coord_transform.reset()
end

return M
