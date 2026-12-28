--- Factory module that creates Husk entities from map spawn definitions.
---@class HuskSpawner
local HuskSpawner = {}

---Return whether `value` is a raw `physics` instance rather than a `HuskSpawnContext`.
---@param value table
---@return boolean
local function isPhysics(value)
    return value.world ~= nil
end

---Spawn a Husk from a map spawn definition.
---Accepts either the legacy `HuskSpawner.spawn(physics, obj)` form or a `HuskSpawnContext`
---(`{ physics = ..., behaviorCtx = ... }`).
---@param physicsOrCtx physics|HuskSpawnContext Physics instance or spawn context table
---@param obj HuskMapObject Map spawn object with `id`, `x`, and `y` fields
---@return Husk|nil husk The spawned Husk, or nil if the object ID is unrecognized
function HuskSpawner.spawn(physicsOrCtx, obj)
    local scantling = HuskRegistry[obj.id]
    if not scantling then
        return nil
    end

    ---@type HuskSpawnContext
    local ctx
    if type(physicsOrCtx) == "table" and isPhysics(physicsOrCtx) then
        ctx = {
            physics = physicsOrCtx --[[@as physics]],
        }
    else
        ctx = physicsOrCtx --[[@as HuskSpawnContext]]
    end
    return scantling.spawn(ctx, obj)
end

---Spawn an inert visual-only preview Husk (no physics body or sensors).
---@param obj HuskMapObject
---@return Husk|nil
function HuskSpawner.spawnInert(obj)
    local scantling = HuskRegistry[obj.id]
    if not scantling then
        return nil
    end

    return scantling.spawn({ inert = true }, obj)
end

---Destroy the physics bodies of all provided Husk entities.
---Call before clearing the husks table on map transition.
---@param husks Husk[] Array of Husk entities to destroy
---@return nil
function HuskSpawner.destroyAll(husks)
    for _, husk in ipairs(husks) do
        husk:destroy()
    end
end

return HuskSpawner
