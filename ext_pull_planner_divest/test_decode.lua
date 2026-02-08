-- Test script: decode the MDT export string and print pull structure
-- Run with: luajit test_decode.lua

-- Set up package path to find our libs and MDT's LibDeflate
package.path = package.path .. ";./?.lua;./MythicDungeonTools/libs/LibDeflate/?.lua"

-- Load LibDeflate directly (no LibStub in standalone)
local LibDeflate = require("LibDeflate")

-- Load our AceSerializer deserializer
local ace = dofile("libs/ace_deserialize.lua")

local export_string = "!9v12oUniq0VODL5IV962Qk1vvUrIQ23q5IHu31XERdSxEjF7fgUeiRvLqjgyM5mZ5maCe)hC2U((5PFkwopmpX7QkOC2H5X5Ln7gfkL4RtYzWmTA(t21hMoYF4gB6FJ3r5kotjEZ87MLH5L3VS9UlBFwF8Yw5YGyQF0SYF1dhE6Y2LzTsWz9ds5Wb9O6DEhMZ0d9C2Pn7oTb96J)6lMe5LDJAHf9d6LfXKAJECK3HIZz69JIxeU1E2S5zJXDOKFmX1oiWGcJsyGmRwz(ZSCnVR1K8g7CUqStqHaGSZA9tOUOb1kWaCMuseszI)E3ADyxaiJ9(IDyxN4V17wHzXQ1aesSQi6k7usgoamuxbIRsRd0nzjrCnunPGqiqqGs3Yiak0mw0zbM6GPeyOIvWHiA9SrzQ)eCG4aPGKMMLzPPCFAAcLFDcob2aJwfCBzgDbxKXrH2GCsXs90vTlRDPcAtQTeNDuLuHR6wIQbQTY6wAovcEu59iST18MBQidDgHQc8Qml8UgnWTGMgmVg2Qj1CtcKsaTaD3CnwQRslETgjBBKtGDNqkJkfKffzy5zgmi3fFiPcXChkOBiCgjbYpIeD0olaiM)HZGDOOsIZeiN8G8nq(aMR6i)bvq)alVcSZI2m4rELiOF3CCwfaiYfURoW1zrUH)XJOXeJKvdKmsei6R5dngpxM2r80veEx)g21WHD1s9Q6B4aS)cPqOPjnSznGyO)ctwjy(JZkyj3v2FwpDumpbpzGmzV5jdXj7BkDfC2zXO4GY(qusSwgKQVlLNfk7T7qSM3)hJDXl7z9UVyOYM7bHHDhULCV72gi3FWM0SVPpd(pzM7Vbk6lTeFFJ33AQ9Z)NVMpEviEcS)u)GnqYfH43ZJ9q02loQhgH6cDDRhNhMe989qa4)7"

-- Strip ! prefix
local data = export_string:sub(2)

-- Decode
local decoded_bytes = LibDeflate:DecodeForPrint(data)
if not decoded_bytes then
    print("ERROR: DecodeForPrint failed")
    return
end

local decompressed = LibDeflate:DecompressDeflate(decoded_bytes)
if not decompressed then
    print("ERROR: DecompressDeflate failed")
    return
end

local ok, deserialized = ace.Deserialize(decompressed)
if not ok then
    print("ERROR: Deserialize failed: " .. tostring(deserialized))
    return
end

-- Print top-level keys
print("=== Top-level keys ===")
for k, v in pairs(deserialized) do
    print("  " .. tostring(k) .. " = " .. type(v))
end

-- Check value subtable
if deserialized.value then
    print("\n=== value keys ===")
    for k, v in pairs(deserialized.value) do
        print("  " .. tostring(k) .. " = " .. type(v))
    end
end

-- Get pulls
local raw_pulls = (deserialized.value and deserialized.value.pulls) or deserialized.pulls
if not raw_pulls then
    print("\nERROR: No pulls found")
    return
end

-- Load MDT enemy data to get NPC names
local mdt_enemies = {}
do
    -- Quick parse of the MDT file to get enemy names
    local MDT_mock = { dungeonEnemies = {}, dungeonTotalCount = {}, dungeonList = {}, dungeonMaps = {}, dungeonSubLevels = {}, mapInfo = {}, mapPOIs = {}, zoneIdToDungeonIdx = {} }
    MDT_mock.L = setmetatable({}, { __index = function(_, k) return k end })
    local env = setmetatable({ MDT = MDT_mock }, { __index = _G })
    local chunk = loadfile("MDT_Legacy/TheWarWithin/PrioryOfTheSacredFlame.lua")
    if chunk then
        setfenv(chunk, env)
        pcall(chunk, "Test")
        local enemies = MDT_mock.dungeonEnemies[115]
        if enemies then
            for idx, enemy in ipairs(enemies) do
                mdt_enemies[idx] = { id = enemy.id, name = enemy.name, count = enemy.count, clone_count = 0 }
                if enemy.clones then
                    for _ in pairs(enemy.clones) do
                        mdt_enemies[idx].clone_count = mdt_enemies[idx].clone_count + 1
                    end
                end
            end
        end
    end
end

-- Print pull data
print("\n=== PULLS ===")
local sorted_pulls = {}
for idx in pairs(raw_pulls) do
    if type(idx) == "number" then
        table.insert(sorted_pulls, idx)
    end
end
table.sort(sorted_pulls)

for _, pull_idx in ipairs(sorted_pulls) do
    local pull_data = raw_pulls[pull_idx]
    print(string.format("\nPull %d:", pull_idx))

    -- Collect all entries
    local entries = {}
    for enemy_idx, clone_list in pairs(pull_data) do
        if type(enemy_idx) == "number" and type(clone_list) == "table" then
            local enemy = mdt_enemies[enemy_idx]
            local name = enemy and enemy.name or "Unknown"
            local npc_id = enemy and enemy.id or 0
            local count = enemy and enemy.count or 0

            local clones = {}
            for _, clone_idx in ipairs(clone_list) do
                table.insert(clones, clone_idx)
            end

            table.insert(entries, {
                enemy_idx = enemy_idx,
                name = name,
                npc_id = npc_id,
                count = count,
                clones = clones,
            })
        elseif type(enemy_idx) == "string" then
            print(string.format("  [string key] %s = %s", enemy_idx, tostring(clone_list)))
        end
    end

    table.sort(entries, function(a, b) return a.enemy_idx < b.enemy_idx end)

    local total_forces = 0
    for _, e in ipairs(entries) do
        local forces = e.count * #e.clones
        total_forces = total_forces + forces
        print(string.format("  enemy[%d] %s (npc=%d, count=%d) x%d clones: %s = %d forces",
            e.enemy_idx, e.name, e.npc_id, e.count, #e.clones,
            table.concat(e.clones, ","), forces))
    end
    print(string.format("  >> Total forces this pull: %d", total_forces))
end
