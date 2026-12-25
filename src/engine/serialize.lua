---Deterministic Lua table serializer with optional preferred key ordering.
---Produces clean, diff-friendly Lua source (`return { ... }`) with 4-space indentation, and parses
---that same subset back into data without ever executing it.

---@class serialize
local serialize = {}

---Format a primitive Lua value for deterministic serialization.
---@param value any
---@return string
local function formatScalar(value)
    local t = type(value)
    if t == "string" then
        return string.format("%q", value)
    elseif t == "number" then
        if value ~= value or value == math.huge or value == -math.huge then
            error("Cannot serialize non-finite number: " .. tostring(value))
        end
        return tostring(value)
    elseif t == "boolean" then
        return tostring(value)
    end
    error("Unsupported value type in serializer: " .. t)
end

---Return true when a table is a contiguous 1..n array with no non-array keys (including `{}`).
---@param tbl table
---@return boolean
function serialize.isArray(tbl)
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
    if serialize.isArray(value) then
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

---Maximum table nesting depth accepted by `serialize.parse`.
local MAX_DEPTH = 32

---Escapes with a fixed meaning; `\ddd` is handled separately.
local ESCAPES = { ["\\"] = "\\", ["\""] = "\"", ["\n"] = "\n", n = "\n", t = "\t", r = "\r" }

local LITERALS = { ["true"] = true, ["false"] = false }

-- Parse helpers take a start position and return the position after what they read plus its value,
-- or nil plus an error message.

---@param message string
---@param pos integer
---@return nil
---@return string
local function parseError(message, pos)
    return nil, string.format("%s at byte %d", message, pos)
end

---Return the position of the next token, skipping whitespace and `--` line comments.
---Block comments are left in place, so they fail as unexpected tokens.
---@param text string
---@param pos integer
---@return integer
local function skipSpace(text, pos)
    pos = text:match("^%s*()", pos)
    while text:find("^%-%-[^%[]", pos) do
        pos = text:match("^[^\n]*%s*()", pos)
    end
    return pos
end

---Parse a double-quoted string whose opening quote is at `start`.
---@param text string
---@param start integer
---@return integer? nextPos
---@return string valueOrErr
local function parseString(text, start)
    local parts = {}
    local pos = start + 1
    while true do
        local plain, stop = text:match("^([^\"\\\n]*)()", pos)
        parts[#parts + 1] = plain
        local char = text:sub(stop, stop)
        if char == "\"" then
            return stop + 1, table.concat(parts)
        elseif char ~= "\\" then
            return parseError("Unterminated string", start)
        end

        local digits = text:match("^%d%d?%d?", stop + 1)
        if digits then
            local byte = tonumber(digits)
            if not byte or byte > 255 then
                return parseError("Invalid string escape", stop)
            end
            parts[#parts + 1] = string.char(byte)
            pos = stop + 1 + #digits
        else
            local escaped = ESCAPES[text:sub(stop + 1, stop + 1)]
            if not escaped then
                return parseError("Invalid string escape", stop)
            end
            parts[#parts + 1] = escaped
            pos = stop + 2
        end
    end
end

---Parse a finite decimal number with an optional leading `-`, fraction, and exponent.
---@param text string
---@param pos integer
---@return integer? nextPos
---@return number|string valueOrErr
local function parseNumber(text, pos)
    local token = text:match("^%-?%d+%.?%d*", pos) or text:match("^%-?%.%d+", pos)
    if not token then
        return parseError("Unexpected token", pos)
    end
    token = token .. (text:match("^[eE][+-]?%d+", pos + #token) or "")
    local value = tonumber(token)
    if not value or text:find("^[%w_.]", pos + #token) then
        return parseError("Malformed number", pos)
    end
    if value == math.huge or value == -math.huge then
        return parseError("Number out of range", pos)
    end
    return pos + #token, value
end

---Parse a string, number, boolean, or nil.
---@param text string
---@param pos integer
---@return integer? nextPos
---@return any valueOrErr
local function parseScalar(text, pos)
    if text:sub(pos, pos) == "\"" then
        return parseString(text, pos)
    end
    local word = text:match("^[%a_][%w_]*", pos)
    if not word then
        return parseNumber(text, pos)
    end
    if word ~= "nil" and LITERALS[word] == nil then
        return parseError("Unexpected identifier '" .. word .. "'", pos)
    end
    return pos + #word, LITERALS[word]
end

---Parse a `name =` or `[scalar] =` table key. Returns `pos` and a nil key for a positional entry.
---@param text string
---@param pos integer
---@return integer? nextPos
---@return any keyOrErr
local function parseKey(text, pos)
    if text:sub(pos, pos) ~= "[" then
        local name, afterName = text:match("^([%a_][%w_]*)()", pos)
        if not name or keywords[name] then
            return pos, nil
        end
        local equals = skipSpace(text, afterName)
        if text:sub(equals, equals) ~= "=" then
            return pos, nil
        end
        return equals + 1, name
    end

    local afterKey, key = parseScalar(text, skipSpace(text, pos + 1))
    if not afterKey then
        return nil, key
    end
    if key == nil then
        return parseError("Table key is nil", pos)
    end
    local close = skipSpace(text, afterKey)
    if text:sub(close, close) ~= "]" then
        return parseError("Expected ']'", close)
    end
    local equals = skipSpace(text, close + 1)
    if text:sub(equals, equals) ~= "=" then
        return parseError("Expected '='", equals)
    end
    return equals + 1, key
end

---Parse a scalar or a table, where `depth` counts the tables already open.
---@param text string
---@param pos integer
---@param depth integer
---@return integer? nextPos
---@return any valueOrErr
local function parseValue(text, pos, depth)
    if text:sub(pos, pos) ~= "{" then
        return parseScalar(text, pos)
    end
    if depth >= MAX_DEPTH then
        return parseError("Tables nested deeper than " .. MAX_DEPTH .. " levels", pos)
    end

    local tbl = {}
    local index = 0
    pos = skipSpace(text, pos + 1)
    while text:sub(pos, pos) ~= "}" do
        local afterKey, key = parseKey(text, pos)
        if not afterKey then
            return nil, key
        end
        if key == nil then
            index = index + 1
            key = index
        end

        local afterValue, value = parseValue(text, skipSpace(text, afterKey), depth + 1)
        if not afterValue then
            return nil, value
        end
        tbl[key] = value

        pos = skipSpace(text, afterValue)
        local separator = text:sub(pos, pos)
        if separator == "," then
            pos = skipSpace(text, pos + 1)
        elseif separator ~= "}" then
            return parseError("Expected ',' or '}'", pos)
        end
    end
    return pos + 1, tbl
end

---Parse text produced by `serialize.lua` without executing it. Anything other than `return` followed by
---one literal value is rejected. `nil` is a valid value, so check `err` to detect failure.
---@param text string
---@return any? value
---@return string? err
function serialize.parse(text)
    local start = text:match("^return%f[^%w_]()", skipSpace(text, 1))
    if not start then
        return nil, "Expected 'return' at the start"
    end
    local pos, value = parseValue(text, skipSpace(text, start), 0)
    if not pos then
        return nil, value
    end
    pos = skipSpace(text, pos)
    if pos <= #text then
        return parseError("Unexpected text after the value", pos)
    end
    return value, nil
end

return serialize
