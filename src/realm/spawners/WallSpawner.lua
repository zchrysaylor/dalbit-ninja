--- Factory module that creates static wall and block colliders from map definitions.
---@class WallSpawner
local WallSpawner = {}

---Create a static rectangle collider tagged `"barrier"` centered on the object's bounding box.
---@param physics physics Physics instance
---@param obj table Map object with `x`, `y`, `width`, and `height` fields
---@return collider wall The resulting static collider
function WallSpawner.spawn(physics, obj)
    local centerX = obj.x + obj.width / 2
    local centerY = obj.y + obj.height / 2
    local wall = physics:collider(centerX, centerY, {
        width = obj.width,
        height = obj.height,
        bodyType = "static",
    })
    wall:addTags("barrier")
    return wall
end

---Create a z-ranged static block collider tagged `"block"` for a compiled map block rectangle.
---@param physics physics Physics instance
---@param rect BlockColliderRect Ground-plane block footprint with `base`, `top`, and `clusterId`
---@return collider blockCollider
function WallSpawner.spawnBlock(physics, rect)
    local centerX = rect.x + rect.width / 2
    local centerY = rect.y + rect.height / 2
    local blockCollider = physics:collider(centerX, centerY, {
        width = rect.width,
        height = rect.height,
        bodyType = "static",
    })
    blockCollider:addTags("block")
    blockCollider.block = {
        base = rect.base,
        top = rect.top,
        clusterId = rect.clusterId,
    }
    return blockCollider
end

---Destroy all wall physics bodies in the provided array.
---@param walls collider[] Array of wall colliders to destroy
---@return nil
function WallSpawner.destroyAll(walls)
    for _, wall in ipairs(walls) do
        wall:destroy()
    end
end

return WallSpawner
