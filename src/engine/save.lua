---Save slots and persistent world state, stored in a versioned format.

local serialize = require("src.engine.serialize")

---@alias SaveStatus "ok"|"missing"|"corrupt"|"newer"
---@alias SaveBucket "chests"|"levers"|"triggers"|"visited"|"defeated"|"callouts"|"items"

---@class SaveCheckpoint
---@field map string
---@field x number
---@field y number
---@field apex number Height step in `TILE_Z` units.

---@class SavePlayer
---@field slots table

---@class SaveSnapshot
---@field checkpoint SaveCheckpoint
---@field player SavePlayer
---@field hanok? table Omitted when the Hanok is absent; fields are owned by the Hanok (`Flight:restore`).

---@class SaveData
---@field format integer
---@field checkpoint? SaveCheckpoint Omitted until the first commit.
---@field player SavePlayer
---@field hanok? table Omitted when the Hanok is absent; fields are owned by the Hanok (`Flight:restore`).
---@field states table<SaveBucket, table<string, any>>

---@class save
local save = {}

---Current save format version.
---@type integer
save.FORMAT = 1

---Upgrades keyed by the format version they migrate from. Each edits `data` in place or returns a
---replacement; the loader updates `data.format`.
---@type table<integer, fun(data: table): table?>
save.migrations = {}

---Data of the active save, or nil when none is loaded.
---@type SaveData?
save.data = nil

---Active slot, or nil when none is loaded.
---@type integer?
save.slot = nil

---Whether `data` has changes that are not stored yet.
---@type boolean
save.dirty = false

---@type SaveBucket[]
local BUCKETS = { "chests", "levers", "triggers", "visited", "defeated", "callouts", "items" }

---@param slot integer
---@return string
local function slotPath(slot)
    return "saves/slot" .. tostring(slot) .. ".lua"
end

---Fill in missing optional fields of current-format `data` in place.
---@param data any
---@return boolean valid False when a required field is missing or any field has the wrong type.
local function normalize(data)
    if type(data) ~= "table" then
        return false
    end

    local checkpoint, player, hanok, states = data.checkpoint, data.player, data.hanok, data.states
    if type(player) ~= "table" or type(states) ~= "table" then
        return false
    end

    if checkpoint ~= nil then
        if type(checkpoint) ~= "table" then
            return false
        end
        checkpoint.apex = checkpoint.apex == nil and 0 or checkpoint.apex
        if
            type(checkpoint.map) ~= "string"
            or type(checkpoint.x) ~= "number"
            or type(checkpoint.y) ~= "number"
            or type(checkpoint.apex) ~= "number"
        then
            return false
        end
    end

    player.slots = player.slots == nil and {} or player.slots
    if type(player.slots) ~= "table" then
        return false
    end

    if hanok ~= nil and type(hanok) ~= "table" then
        return false
    end

    for _, bucket in ipairs(BUCKETS) do
        states[bucket] = states[bucket] == nil and {} or states[bucket]
        if type(states[bucket]) ~= "table" then
            return false
        end
    end
    return true
end

---Upgrade `data` to the current format and fill in missing optional fields. May modify `data`.
---@param data any
---@return SaveStatus status "ok", "corrupt", or "newer".
---@return SaveData? upgraded Only when `status` is "ok".
local function upgrade(data)
    local format = type(data) == "table" and data.format
    if type(format) ~= "number" or format < 1 or math.floor(format) ~= format then
        return "corrupt", nil
    end
    if format > save.FORMAT then
        return "newer", nil
    end

    for version = format, save.FORMAT - 1 do
        local migrate = save.migrations[version]
        if not migrate then
            return "corrupt", nil
        end
        data = migrate(data) or data
        data.format = version + 1
    end
    if not normalize(data) then
        return "corrupt", nil
    end
    return "ok", data
end

---Storage validator. Newer saves pass, so they are reported rather than replaced by an older backup.
---@param data any
---@return boolean
local function isUsable(data)
    return upgrade(Util.deepCopy(data)) ~= "corrupt"
end

---Write `data` to the active slot and make it the active save. A failed write changes neither
---`save.data` nor `save.dirty`.
---@param data SaveData
---@return boolean ok
---@return string? err
local function store(data)
    local ok, err = Storage.write(slotPath(save.slot), data, isUsable)
    if ok then
        save.data = data
        save.dirty = false
    else
        print("Could not write save: " .. tostring(err))
    end
    return ok, err
end

---Load `slot` and make it the active save, upgrading older formats.
---"missing" activates the slot with no data. "corrupt" and "newer" leave the active save untouched.
---A failed migration write still returns "ok" with `save.dirty = true`.
---@param slot integer
---@return SaveStatus
function save.load(slot)
    local stored, raw = Storage.read(slotPath(slot), isUsable)
    if stored == "missing" then
        save.slot = slot
        save.data = nil
        save.dirty = false
        return "missing"
    end
    if stored == "corrupt" then
        return "corrupt"
    end

    local format = raw.format
    local status, data = upgrade(raw)
    if status ~= "ok" or not data then
        return status
    end

    save.slot = slot
    save.data = data
    save.dirty = format < save.FORMAT
    if save.dirty then
        store(data)
    end
    return "ok"
end

---Start a fresh save in `slot` and make it active. Nothing is stored until the first `commit`.
---@param slot integer
---@return nil
function save.new(slot)
    local states = {}
    for _, bucket in ipairs(BUCKETS) do
        states[bucket] = {}
    end
    save.slot = slot
    save.data = {
        format = save.FORMAT,
        player = { slots = {} },
        states = states,
    }
    save.dirty = false
end

---Replace the checkpoint, player, and Hanok parts of the active save and store it.
---Does nothing when no save is loaded. Raises an error if `snapshot` is malformed or holds data that
---cannot be serialized. The active save changes only when the write succeeds.
---@param snapshot SaveSnapshot
---@return boolean ok
---@return string? err
function save.commit(snapshot)
    if not save.data then
        return false, "no active save"
    end
    local data = Util.deepCopy(snapshot) --[[@as SaveData]]
    data.format = save.FORMAT
    data.states = save.data.states
    assert(data.checkpoint and normalize(data), "Save.commit: malformed snapshot")
    return store(data)
end

---Store any unsaved changes to the active save. Does nothing when no save is loaded or a new one has
---not been committed yet.
---@return nil
function save.flush()
    if save.data and save.data.checkpoint and save.dirty then
        store(save.data)
    end
end

---Return a copy of the persistent state recorded for `key`, or nil if there is none.
---@param bucket SaveBucket
---@param key string
---@return any?
function save.getState(bucket, key)
    if not save.data then
        return nil
    end
    local entries = assert(save.data.states[bucket], "Unknown save bucket")
    return Util.deepCopy(entries[key])
end

---Record persistent state for `key` in the active save. Nil and false remove the entry.
---Validates serializability eagerly and raises immediately on an unknown bucket or unserializable value.
---Does nothing when no save is loaded.
---@param bucket SaveBucket
---@param key string
---@param value any Plain serializable data.
---@return nil
function save.setState(bucket, key, value)
    if not save.data then
        return
    end
    local entries = assert(save.data.states[bucket], "Unknown save bucket")
    if value == false then
        value = nil
    end
    if value ~= nil then
        serialize.lua(value)
    end
    if type(value) ~= "table" and entries[key] == value then
        return
    end
    entries[key] = Util.deepCopy(value)
    save.dirty = true
end

return save
