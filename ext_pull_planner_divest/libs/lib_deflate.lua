-- LibDeflate Wrapper
-- Loads the full LibDeflate library in standalone mode (no LibStub dependency)
-- LibDeflate.lua is pure Lua and LuaJIT-compatible

local M = {}

-- LibDeflate checks for LibStub global; ensure it's nil so it falls through
-- to standalone mode (LibDeflate = {} without LibStub registration)
local saved_LibStub = rawget(_G, "LibStub")
rawset(_G, "LibStub", nil)

-- Try loading via require (relative to this plugin)
local ok, LibDeflate = pcall(require, "MythicDungeonTools/libs/LibDeflate/LibDeflate")

-- Restore LibStub
rawset(_G, "LibStub", saved_LibStub)

if not ok then
    error("[PullPlanner] Failed to load LibDeflate: " .. tostring(LibDeflate))
end

M.lib = LibDeflate

--- Decode a "print-safe" encoded string (MDT export format)
---@param str string The encoded string (with ! prefix stripped)
---@return string|nil decoded The raw compressed bytes, or nil on error
function M.DecodeForPrint(str)
    return LibDeflate:DecodeForPrint(str)
end

--- Decompress a DEFLATE-compressed string
---@param str string The compressed bytes
---@return string|nil decompressed The decompressed data, or nil on error
function M.DecompressDeflate(str)
    return LibDeflate:DecompressDeflate(str)
end

return M
