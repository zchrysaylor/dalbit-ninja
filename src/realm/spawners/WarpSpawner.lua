--- Factory module that creates warp-trigger colliders and resolves map transitions.
---@class WarpSpawner
local WarpSpawner = {}

-- Warps reach one default body height above their surface, so 2-step ledges and bridge decks clear them.
local WARP_Z_HEIGHT = 2 * TILE_Z

---Create a static rectangle collider tagged `"warp"` for a warp zone and attach its destination and instance metadata.
---@param physics physics Physics instance
---@param obj WarpSpawnSpec Map warp object with `x`, `y`, `width`, `height`, and `destMap` or `id` fields
---@return collider warp The resulting static collider tagged as a warp
function WarpSpawner.spawn(physics, obj)
    local centerX = obj.x + obj.width / 2
    local centerY = obj.y + obj.height / 2
    local warp = physics:collider(centerX, centerY, {
        width = obj.width,
        height = obj.height,
        bodyType = "static",
    })

    local destination = nil
    if obj.destMap then
        destination = {
            mapName = obj.destMap,
            spawnId = obj.destSpawnId,
            destX = obj.destX,
            destY = obj.destY,
            destApex = obj.destApex,
            facing = obj.facing,
        }
    end

    warp:addTags("warp")
    warp:setUserData({
        id = obj.id,
        uid = obj.uid,
        apex = obj.apex or 0,
        props = Util.deepCopy(obj.props),
        trigger = obj.trigger,
        destination = destination,
    })

    return warp
end

---Check if the player is touching any warp at its height; if so, return its destination.
---Warp contacts stay touching even though `preSolve` disables their pushout via the `"warp"` ignore rules.
---@param player Player
---@param warps collider[] Array of warps
---@param isTriggerAllowed? fun(trigger: string): boolean Predicate gating warps that declare a `trigger`.
---@return WarpDestination|nil destination The map transition data, or nil if no warp is triggered
function WarpSpawner.check(player, warps, isTriggerAllowed)
    local minZ, maxZ = Height.getZRange(player)
    for _, warp in ipairs(warps) do
        if warp:hasTag("warp") and Collision.isColliding(player.collider, warp) then
            local data = warp:getUserData()
            if data and (data.destination or data.id) then
                local allowed = true
                if data.trigger and isTriggerAllowed then
                    allowed = isTriggerAllowed(data.trigger) == true
                end
                local warpZ = Height.toPixels(data.apex)
                if allowed and Height.rangesOverlap(minZ, maxZ, warpZ, warpZ + WARP_Z_HEIGHT) then
                    local dest = data.destination or (data.id and MapTransitions[data.id])
                    if dest then
                        return dest
                    end
                end
            end
        end
    end
    return nil
end

---Destroy all warps in the provided array.
---@param warps collider[] Array of warps to destroy
---@return nil
function WarpSpawner.destroyAll(warps)
    for _, warp in ipairs(warps) do
        warp:destroy()
    end
end

return WarpSpawner
