---Flat boolean trigger flags persisted in `Save` (`triggers` bucket) with an ephemeral fallback
---when no save slot is active, plus parsing and evaluation of `"id"` / `"!id"` trigger conditions.
---@class triggers
local triggers = {}

---Options for `triggers.set`.
---@class TriggerSetOpts
---@field flush? boolean Flush the active save immediately after storing the change.

---Module-local trigger flags used when no save slot is active (e.g. scenarios and playtests).
---@type table<string, boolean>
local ephemeral = {}

---Return whether `id` is a valid flat trigger identifier (`[A-Za-z0-9_.-]+`).
---@param id any
---@return boolean
function triggers.validId(id)
    return type(id) == "string" and id:match("^[%w_%-%.]+$") ~= nil
end

---Parse a flat trigger condition (`"lever_a"` or `"!lever_a"`).
---@param expr any
---@return string? id Trigger identifier, or nil when `expr` is not a valid condition.
---@return boolean inverted True when the condition requires the trigger to be unset.
function triggers.parseCondition(expr)
    if type(expr) ~= "string" then
        return nil, false
    end
    local inverted = expr:sub(1, 1) == "!"
    local id = inverted and expr:sub(2) or expr
    if not triggers.validId(id) then
        return nil, false
    end
    return id, inverted
end

---Return whether trigger `id` is currently set.
---@param id string
---@return boolean
function triggers.isSet(id)
    if not triggers.validId(id) then
        return false
    end
    if Save.data then
        return Save.getState("triggers", id) == true
    end
    return ephemeral[id] == true
end

---Return whether `record` is allowed by its top-level `trigger` condition.
---A missing condition allows the record; invalid conditions fail closed.
---@param record? any
---@return boolean
function triggers.allows(record)
    if type(record) ~= "table" then
        return true
    end
    local expr = record.trigger
    if expr == nil then
        return true
    end
    local id, inverted = triggers.parseCondition(expr)
    if not id then
        return false
    end
    local set = triggers.isSet(id)
    if inverted then
        return not set
    end
    return set
end

---Set trigger `id` to `on`, persisting to the active save (or the ephemeral fallback).
---Returns false without notifying when the value is unchanged; broadcasts
---`Events.REALM_TRIGGER_CHANGED` on every actual change.
---@param id string Valid trigger identifier.
---@param on boolean New value.
---@param opts? TriggerSetOpts
---@return boolean changed
function triggers.set(id, on, opts)
    assert(triggers.validId(id), "Invalid trigger id: " .. tostring(id))
    assert(type(on) == "boolean", "Trigger value must be a boolean")
    if triggers.isSet(id) == on then
        return false
    end
    if Save.data then
        Save.setState("triggers", id, on and true or nil)
        if opts and opts.flush then
            Save.flush()
        end
    else
        ephemeral[id] = on and true or nil
    end
    Herald.decree(Events.REALM_TRIGGER_CHANGED, id, on)
    return true
end

---Clear module-local ephemeral trigger flags (no effect on the active save).
---@return nil
function triggers.resetEphemeral()
    ephemeral = {}
end

return triggers
