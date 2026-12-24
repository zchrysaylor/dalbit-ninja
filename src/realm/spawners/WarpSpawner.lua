--- Factory module that creates warp-trigger colliders and resolves map transitions.
---@class WarpSpawner
local WarpSpawner = {}

-- Warps reach one default body height above their surface, so 2-step ledges and bridge decks clear them.
local WARP_Z_HEIGHT = 2 * TILE_Z

---Create a static rectangle collider tagged `"warp"` for a warp zone and attach its destination and instance metadata.
---@param physics physics Physics instance
---@param obj WarpSpawnSpec Map warp object with `id`, `x`, `y`, `width`, and `height` fields
---@return collider warp The resulting static collider tagged as a warp
function WarpSpawner.spawn(physics, obj)
    local centerX = obj.x + obj.width / 2
    local centerY = obj.y + obj.height / 2
    local warp = physics:collider(centerX, centerY, {
        width = obj.width,
        height = obj.height,
        bodyType = "static",
    })

    warp:addTags("warp")
    warp:setUserData({
        id = obj.id,
        uid = obj.uid,
        apex = obj.apex or 0,
        props = Util.deepCopy(obj.props),
    })

    return warp
end

---Check if the player is touching any warp at its height; if so, return its destination.
---Warp contacts stay touching even though `preSolve` disables their pushout via the `"warp"` ignore rules.
---@param player Player
---@param warps collider[] Array of warps
---@return WarpDestination|nil destination The map transition data, or nil if no warp is triggered
function WarpSpawner.check(player, warps)
    local minZ, maxZ = Height.getZRange(player)
    for _, warp in ipairs(warps) do
        if warp:hasTag("warp") and Collision.isColliding(player.collider, warp) then
            local data = warp:getUserData()
            if data and data.id then
                local warpZ = Height.toPixels(data.apex)
                if Height.rangesOverlap(minZ, maxZ, warpZ, warpZ + WARP_Z_HEIGHT) then
                    return MapTransitions[data.id]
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
