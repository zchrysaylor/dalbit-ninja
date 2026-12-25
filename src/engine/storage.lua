---Named value storage with a `.bak` copy of each previous version. Defaults to an in-memory backend so
---tests and scenarios never touch the disk; the normal boot path opts in to real files with `useDisk()`.

local serialize = require("src.engine.serialize")

---@alias StorageStatus "ok"|"missing"|"corrupt"

---Returns whether a parsed value is usable; an unusable one counts as corrupt.
---@alias StorageValidator fun(value: any): boolean

---@class storage
local storage = {}

---In-memory backend contents: serialized text keyed by path.
---@type table<string, string>
storage.files = {}

-- Whether storage uses the LÖVE save directory instead of `files`.
local onDisk = false

---Return the stored text at `path`, or nil if there is none.
---@param path string
---@return string?
local function readText(path)
    if not onDisk then
        return storage.files[path]
    end
    if not love.filesystem.getInfo(path, "file") then
        return nil
    end
    -- An unreadable file counts as corrupt rather than missing.
    return love.filesystem.read(path) or ""
end

---Replace the stored text at `path`, creating its parent directory.
---@param path string
---@param text string
---@return boolean ok
---@return string? err
local function writeText(path, text)
    if not onDisk then
        storage.files[path] = text
        return true, nil
    end
    local parent = path:match("^(.*)/")
    if parent and not love.filesystem.createDirectory(parent) then
        return false, "Could not create directory: " .. parent
    end
    return love.filesystem.write(path, text)
end

---Read and parse one file without falling back to its backup.
---@param path string
---@param validator? StorageValidator
---@return StorageStatus status
---@return any? value
---@return string? text Text `value` was parsed from.
local function readFile(path, validator)
    local text = readText(path)
    if not text then
        return "missing", nil
    end
    local value, err = serialize.parse(text)
    if err or (validator and not validator(value)) then
        return "corrupt", nil
    end
    return "ok", value, text
end

---Switch from the in-memory backend to files in the LÖVE save directory.
---@return nil
function storage.useDisk()
    onDisk = true
end

---Read the value stored at `path`, falling back to its backup when the main file is missing or corrupt.
---@param path string
---@param validator? StorageValidator
---@return StorageStatus status
---@return any? value Stored value, only when `status` is "ok".
function storage.read(path, validator)
    local status, value = readFile(path, validator)
    if status == "ok" then
        return status, value
    end
    local backupStatus, backupValue = readFile(path .. ".bak", validator)
    if backupStatus == "missing" then
        return status, nil
    end
    return backupStatus, backupValue
end

---Store a plain data value at `path`, keeping the version it replaces as `<path>.bak`.
---Raises an error if `value` contains data that cannot be serialized.
---@param path string
---@param value any
---@param validator? StorageValidator Keeps an unusable main file from replacing the backup.
---@return boolean ok
---@return string? err
function storage.write(path, value, validator)
    local text = serialize.lua(value)
    local _, parseError = serialize.parse(text)
    if parseError then
        return false, "Value cannot be read back: " .. parseError
    end

    -- The backup is complete before the main file changes, so an interrupted write always leaves one intact.
    -- Never let a corrupt main file replace a backup that may still be good.
    local status, _, previousText = readFile(path, validator)
    if status == "ok" and previousText then
        local ok, err = writeText(path .. ".bak", previousText)
        if not ok then
            return false, err
        end
    end
    return writeText(path, text)
end

return storage
