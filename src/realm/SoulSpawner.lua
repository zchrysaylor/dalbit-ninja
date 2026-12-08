--- Factory module that creates Soul NPC entities from map spawn definitions.
---@class SoulSpawner
local SoulSpawner = {}

---Spawn an NPC Soul from a map spawn definition.
---@param ctx SoulSpawnContext Spawn context (`{ physics, player, navGraph?, inert? }`)
---@param obj SoulMapObject Map spawn object with `id`, `x`, and `y` fields
---@return Soul|nil soul The spawned Soul, or nil if the object ID is unrecognized
function SoulSpawner.spawn(ctx, obj)
    local scantling = SoulRegistry[obj.id]
    if not scantling then
        return nil
    end

    return scantling.spawn(ctx, obj)
end

---Spawn an inert visual-only preview Soul (no physics body, sensors, or AI).
---@param obj SoulMapObject
---@return Soul|nil
function SoulSpawner.spawnInert(obj)
    return SoulSpawner.spawn({ inert = true }, obj)
end

---Destroy the physics bodies of all provided Soul entities.
---Call before clearing the souls table on map transition.
---@param souls Soul[] Array of Soul entities to destroy
---@return nil
function SoulSpawner.destroyAll(souls)
    for _, soul in ipairs(souls) do
        soul:destroy()
    end
end

return SoulSpawner
