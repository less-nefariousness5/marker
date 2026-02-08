-- Standalone AceSerializer-3.0 Deserializer
-- Extracted from MythicDungeonTools/libs/AceSerializer-3.0/AceSerializer-3.0.lua
-- Only the Deserialize function is needed for MDT import

local strbyte, strchar, gsub, gmatch = string.byte, string.char, string.gsub, string.gmatch
local error, pcall, tonumber, tostring = error, pcall, tonumber, tostring

local M = {}

local inf = math.huge
local serInf, serInfMac = "1.#INF", "inf"
local serNegInf, serNegInfMac = "-1.#INF", "-inf"

local function DeserializeStringHelper(escape)
    if escape < "~\122" then
        return strchar(strbyte(escape, 2, 2) - 64)
    elseif escape == "~\122" then
        return "\030"
    elseif escape == "~\123" then
        return "\127"
    elseif escape == "~\124" then
        return "\126"
    elseif escape == "~\125" then
        return "\094"
    end
    error("DeserializeStringHelper got called for '" .. escape .. "'")
end

local function DeserializeNumberHelper(number)
    if number == serNegInf or number == serNegInfMac then
        return -inf
    elseif number == serInf or number == serInfMac then
        return inf
    else
        return tonumber(number)
    end
end

local function DeserializeValue(iter, single, ctl, data)
    if not single then
        ctl, data = iter()
    end

    if not ctl then
        error("Supplied data misses AceSerializer terminator ('^^')")
    end

    if ctl == "^^" then
        return
    end

    local res

    if ctl == "^S" then
        res = gsub(data, "~.", DeserializeStringHelper)
    elseif ctl == "^N" then
        res = DeserializeNumberHelper(data)
        if not res then
            error("Invalid serialized number: '" .. tostring(data) .. "'")
        end
    elseif ctl == "^F" then
        local ctl2, e = iter()
        if ctl2 ~= "^f" then
            error("Invalid serialized floating-point number, expected '^f', not '" .. tostring(ctl2) .. "'")
        end
        local m = tonumber(data)
        e = tonumber(e)
        if not (m and e) then
            error("Invalid serialized floating-point number, got '" .. tostring(m) .. "' and '" .. tostring(e) .. "'")
        end
        res = m * (2 ^ e)
    elseif ctl == "^B" then
        res = true
    elseif ctl == "^b" then
        res = false
    elseif ctl == "^Z" then
        res = nil
    elseif ctl == "^T" then
        res = {}
        local k, v
        while true do
            ctl, data = iter()
            if ctl == "^t" then break end
            k = DeserializeValue(iter, true, ctl, data)
            if k == nil then
                error("Invalid AceSerializer table format (no table end marker)")
            end
            ctl, data = iter()
            v = DeserializeValue(iter, true, ctl, data)
            if v == nil then
                error("Invalid AceSerializer table format (no table end marker)")
            end
            res[k] = v
        end
    else
        error("Invalid AceSerializer control code '" .. ctl .. "'")
    end

    if not single then
        return res, DeserializeValue(iter)
    else
        return res
    end
end

--- Deserialize an AceSerializer-encoded string
---@param str string The serialized data
---@return boolean success, any ... The deserialized values (or error message on failure)
function M.Deserialize(str)
    str = gsub(str, "[%c ]", "")

    local iter = gmatch(str, "(^.)([^^]*)")
    local ctl, data = iter()
    if not ctl or ctl ~= "^1" then
        return false, "Supplied data is not AceSerializer data (rev 1)"
    end

    return pcall(DeserializeValue, iter)
end

return M
