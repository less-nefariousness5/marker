-- M+ Pull Planner: MDT Export String Decoder
-- Decodes MDT export strings into pull tables with exact clone references
--
-- Pipeline: Strip "!" prefix → LibDeflate:DecodeForPrint() → DecompressDeflate() → AceSerializer:Deserialize()
-- Output: { [pullIdx] = { {enemy_idx=N, clone_idx=N}, ... } }, dungeon_index

local lib_deflate = require("libs/lib_deflate")
local ace = require("libs/ace_deserialize")

local M = {}

--- Decode an MDT export string into pull definitions
---@param export_string string The MDT export string (starts with "!")
---@return table|nil pulls Table of pulls: [pullIdx] = { {enemy_idx, clone_idx}, ... }
---@return number|nil dungeon_index The MDT dungeon index
---@return string|nil error Error message if decoding failed
function M.decode(export_string)
    if not export_string or type(export_string) ~= "string" or #export_string < 2 then
        return nil, nil, "Invalid export string"
    end

    -- Strip "!" prefix
    local data = export_string
    if data:sub(1, 1) == "!" then
        data = data:sub(2)
    end

    -- Step 1: Decode from print-safe encoding
    local decoded_bytes = lib_deflate.DecodeForPrint(data)
    if not decoded_bytes then
        return nil, nil, "LibDeflate:DecodeForPrint failed"
    end

    -- Step 2: Decompress DEFLATE
    local decompressed = lib_deflate.DecompressDeflate(decoded_bytes)
    if not decompressed then
        return nil, nil, "LibDeflate:DecompressDeflate failed"
    end

    -- Step 3: Deserialize AceSerializer data
    local ok, deserialized = ace.Deserialize(decompressed)
    if not ok then
        return nil, nil, "AceSerializer:Deserialize failed: " .. tostring(deserialized)
    end

    if type(deserialized) ~= "table" then
        return nil, nil, "Deserialized data is not a table"
    end

    -- Extract dungeon index (preset.value.currentDungeonIdx or top-level)
    local dungeon_index = (deserialized.value and deserialized.value.currentDungeonIdx) or deserialized.currentDungeonIdx

    -- Extract pull definitions
    -- MDT format: pulls[pullIdx][enemyIdx] = {clone_idx, clone_idx, ...}
    -- where numeric keys are enemy indices and string key "color" is skipped
    local raw_pulls = deserialized.value and deserialized.value.pulls
    if not raw_pulls then
        -- Try top-level pulls (some MDT versions)
        raw_pulls = deserialized.pulls
    end

    if not raw_pulls then
        return nil, dungeon_index, "No pull data found in decoded string"
    end

    local pulls = {}

    for pull_idx, pull_data in pairs(raw_pulls) do
        if type(pull_idx) == "number" and type(pull_data) == "table" then
            pulls[pull_idx] = {}

            for enemy_idx, clone_list in pairs(pull_data) do
                -- Skip non-numeric keys (e.g., "color")
                if type(enemy_idx) == "number" and type(clone_list) == "table" then
                    for _, clone_idx in ipairs(clone_list) do
                        if type(clone_idx) == "number" then
                            table.insert(pulls[pull_idx], {
                                enemy_idx = enemy_idx,
                                clone_idx = clone_idx,
                            })
                        end
                    end
                end
            end
        end
    end

    return pulls, dungeon_index, nil
end

return M
