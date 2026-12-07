--- Factory module that creates Soul NPC entities from map spawn definitions.
---@class SoulSpawner
local SoulSpawner = {}

---Spawn an NPC Soul from a map spawn definition.
---@param physics physics Physics instance
---@param player Player
---@param obj SoulMapObject Map spawn object with at minimum `id` (or `name`), `x`, and `y` fields
---@param realm? Realm Owning Realm (provides `mapData` and `navGraph` for height-aware NPC AI)
---@return Soul|nil soul The spawned Soul, or nil if the object type is unrecognized
function SoulSpawner.spawn(physics, player, obj, realm)
    local key = type(obj.id) == "string" and obj.id or obj.name
    local scantling = SoulRegistry[key]
    if not scantling then
        return nil
    end

    local soul = scantling.spawn({
        physics = physics,
        player = player,
    }, obj)
    if soul and realm then
        soul.realm = realm
    end
    return soul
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
