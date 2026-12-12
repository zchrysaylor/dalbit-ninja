---Deterministic Lua table serializer with optional preferred key ordering.
---Produces clean, diff-friendly Lua source (`return { ... }`) with 4-space indentation.

---@class serialize
local serialize = {}

---Format a primitive Lua value for deterministic serialization.
---@param value any
---@return string
local function formatScalar(value)
    local t = type(value)
    if t == "string" then
        return string.format("%q", value)
    elseif t == "number" or t == "boolean" then
        return tostring(value)
    end
    error("Unsupported value type in serializer: " .. t)
end

---Return true when a table is a contiguous 1..n array with no non-array keys.
---@param tbl table
---@return boolean
local function isArray(tbl)
    local n = #tbl
    local count = 0
    for k in pairs(tbl) do
        count = count + 1
        if type(k) ~= "number" or k < 1 or k > n or math.floor(k) ~= k then
            return false
        end
    end
    return count == n
end

---Compare two table keys using optional `keyOrder` ranks, then lexicographically.
---@param keyOrder? table<string, integer>
---@return fun(a: any, b: any): boolean
local function makeKeyComparator(keyOrder)
    return function(a, b)
        local oa = (keyOrder and keyOrder[a]) or 100
        local ob = (keyOrder and keyOrder[b]) or 100
        if oa ~= ob then
            return oa < ob
        end
        return tostring(a) < tostring(b)
    end
end

local keywords = {}
local reserved =
    "and break do else elseif end false for function goto if in local nil not or repeat return then true until while"
for word in reserved:gmatch("%S+") do
    keywords[word] = true
end

local function formatKey(k)
    if type(k) == "string" and k:match("^[%a_][%w_]*$") and not keywords[k] then
        return k
    end
    return "[" .. formatScalar(k) .. "]"
end

---Format a flat scalar-only record onto one compact line.
---@param tbl table
---@param compareKeys fun(a: any, b: any): boolean
---@return boolean isFlat
---@return string? formatted
local function tryFormatFlatRecord(tbl, compareKeys)
    local keys = {}
    for k, v in pairs(tbl) do
        if type(v) == "table" or type(k) ~= "string" then
            return false, nil
        end
        keys[#keys + 1] = k
    end

    table.sort(keys, compareKeys)

    local parts = {}
    for i = 1, #keys do
        local k = keys[i]
        parts[i] = formatKey(k) .. " = " .. formatScalar(tbl[k])
    end
    return true, "{ " .. table.concat(parts, ", ") .. " }"
end

---Recursively format a Lua value deterministically with 4-space indentation.
---@param value any
---@param indent string
---@param compareKeys fun(a: any, b: any): boolean
---@return string
local function formatValue(value, indent, compareKeys)
    if type(value) ~= "table" then
        return formatScalar(value)
    end

    if next(value) == nil then
        return "{}"
    end

    local nextIndent = indent .. "    "
    if isArray(value) then
        local lines = { "{" }
        for i = 1, #value do
            local item = value[i]
            local rendered
            if type(item) == "table" then
                local flat, flatStr = tryFormatFlatRecord(item, compareKeys)
                rendered = flat and flatStr or formatValue(item, nextIndent, compareKeys)
            else
                rendered = formatScalar(item)
            end
            lines[#lines + 1] = nextIndent .. rendered .. ","
        end
        lines[#lines + 1] = indent .. "}"
        return table.concat(lines, "\n")
    end

    local flat, flatStr = tryFormatFlatRecord(value, compareKeys)
    if flat and #flatStr <= 80 then
        return flatStr
    end

    local keys = {}
    for k in pairs(value) do
        keys[#keys + 1] = k
    end
    table.sort(keys, compareKeys)

    local lines = { "{" }
    for i = 1, #keys do
        local k = keys[i]
        lines[#lines + 1] = nextIndent .. formatKey(k) .. " = " .. formatValue(value[k], nextIndent, compareKeys) .. ","
    end
    lines[#lines + 1] = indent .. "}"
    return table.concat(lines, "\n")
end

---Serialize `value` into a deterministic Lua module chunk (`return <formatted>\n`).
---@param value any
---@param keyOrder? table<string, integer> Optional preferred ordering for string table keys.
---@return string
function serialize.lua(value, keyOrder)
    return "return " .. formatValue(value, "", makeKeyComparator(keyOrder)) .. "\n"
end

return serialize
