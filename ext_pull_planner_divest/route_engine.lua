-- M+ Pull Planner: Route Engine (Clone-Based)
-- Route progression state machine using exact clone completion tracking
-- Each clone is globally unique — no double-counting possible

local M = {}

-- State
local current_pull_index = 1
local pull_status = {}         -- [pull_index] = "pending" | "active" | "cleared"
local total_required = 0
local manual_override = nil    -- { index = N, time = T }
local current_dungeon = nil
local total_pulls = 0

function M.initialize(dungeon, num_pulls)
    if not dungeon then return end
    current_dungeon = dungeon

    current_pull_index = 1
    pull_status = {}
    total_required = dungeon.total_count or 0
    manual_override = nil
    total_pulls = num_pulls or 0

    for i = 1, total_pulls do
        pull_status[i] = "pending"
    end
end

function M.update(scanner)
    if not current_dungeon or total_pulls == 0 then return end

    -- Check each pull's clone completion
    for i = 1, total_pulls do
        local killed, total = scanner.get_pull_completion(i)

        if total > 0 and killed >= total then
            pull_status[i] = "cleared"
        elseif killed > 0 then
            pull_status[i] = "active"
        else
            -- Check if living mobs visible for this pull (combat = active)
            local living = scanner.get_living_mobs_for_pull(i)
            if #living > 0 then
                -- Only mark active if player is near (within 60 yards)
                local player = core.object_manager.get_local_player()
                if player then
                    local ok, player_pos = pcall(function() return player:get_position() end)
                    if ok and player_pos then
                        for _, obj in ipairs(living) do
                            local mob_ok, mob_pos = pcall(function() return obj:get_position() end)
                            if mob_ok and mob_pos and player_pos:dist_to(mob_pos) < 60 then
                                pull_status[i] = "active"
                                break
                            end
                        end
                    end
                end
            end
            -- else: remains "pending" or whatever it was
        end
    end

    -- Handle manual override timeout
    if manual_override then
        local now = core.time()
        if now - manual_override.time > 10 then
            if pull_status[manual_override.index] == "cleared" then
                manual_override = nil
            end
        end
    end

    -- Auto-advance current pull to first non-cleared
    if not manual_override then
        local found = false
        for i = 1, total_pulls do
            if pull_status[i] ~= "cleared" then
                current_pull_index = i
                found = true
                break
            end
        end
        if not found then
            current_pull_index = total_pulls
        end
    else
        current_pull_index = manual_override.index
    end
end

function M.get_current_pull()
    -- Return a table with the pull index for compatibility
    if total_pulls == 0 then return nil end
    return { index = current_pull_index }
end

function M.get_current_pull_index()
    return current_pull_index
end

function M.get_next_pull()
    if total_pulls == 0 then return nil end
    local next_idx = current_pull_index + 1
    if next_idx > total_pulls then return nil end
    return { index = next_idx }, next_idx
end

function M.get_pull_status(index)
    return pull_status[index] or "pending"
end

function M.get_count_info(scanner)
    local killed_forces = 0
    if scanner then
        killed_forces = scanner.get_total_forces_killed()
    end

    return {
        killed = killed_forces,
        total = total_required,
        pct = total_required > 0 and (killed_forces / total_required * 100) or 0,
        pull_index = current_pull_index,
        total_pulls = total_pulls,
    }
end

function M.set_pull(index)
    if total_pulls == 0 then return end
    if index < 1 then index = 1 end
    if index > total_pulls then index = total_pulls end

    manual_override = { index = index, time = core.time() }
    current_pull_index = index
end

function M.next_pull()
    M.set_pull(current_pull_index + 1)
end

function M.prev_pull()
    M.set_pull(current_pull_index - 1)
end

function M.reset()
    if current_dungeon then
        M.initialize(current_dungeon, total_pulls)
    end
end

function M.get_dungeon()
    return current_dungeon
end

return M
