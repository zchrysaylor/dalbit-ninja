--- Factory module that creates Husk entities from map spawn definitions.
---@class HuskSpawner
local HuskSpawner = {}

---Spawn a Husk from a map spawn definition.
---@param physics physics Physics instance
---@param obj HuskMapObject Map spawn object with `id`, `x`, and `y` fields
---@return Husk|nil husk The spawned Husk, or nil if the object ID is unrecognized
function HuskSpawner.spawn(physics, obj)
    local scantling = HuskRegistry[obj.id]
    if not scantling then
        return nil
    end

    return scantling.spawn({
        physics = physics,
    }, obj)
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
