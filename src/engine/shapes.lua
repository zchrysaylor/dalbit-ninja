-- Constructors for collider shapes in body-local coordinates.
---@class shapes
local shapes = {}

---Create a centered rectangle shape.
---@param width number
---@param height number
---@return love.PolygonShape
function shapes.rectangle(width, height)
    return love.physics.newRectangleShape(width, height)
end

---Create a centered rectangle with beveled corners.
---@param width number
---@param height number
---@param bevel number Corner inset in pixels
---@return love.PolygonShape
function shapes.octagon(width, height, bevel)
    return love.physics.newPolygonShape(
        -width / 2,
        -height / 2 + bevel,
        -width / 2 + bevel,
        -height / 2,
        width / 2 - bevel,
        -height / 2,
        width / 2,
        -height / 2 + bevel,
        width / 2,
        height / 2 - bevel,
        width / 2 - bevel,
        height / 2,
        -width / 2 + bevel,
        height / 2,
        -width / 2,
        height / 2 - bevel
    )
end

-- Box2D polygons allow at most 8 vertices: 7 points along the arc plus the apex.
local ARC_POINTS = 7

---Create a convex slash arc (a pie wedge) opening along a direction from the body center
---(shifted by optional `offsetX`/`offsetY`). The wedge's apex sits `backOffset` pixels behind
---the origin so the arc also covers targets hugging the wielder's sides.
---@param dirX number Opening direction X component (normalized).
---@param dirY number Opening direction Y component (normalized).
---@param radius number Reach from the origin to the arc edge.
---@param spread number Angle covered by the arc in radians; at most pi so the wedge stays convex.
---@param backOffset? number Distance the apex sits behind the origin. Defaults to 0.
---@param offsetX? number Horizontal offset from body center. Defaults to 0.
---@param offsetY? number Vertical offset from body center. Defaults to 0.
---@return love.PolygonShape
function shapes.arc(dirX, dirY, radius, spread, backOffset, offsetX, offsetY)
    assert(spread > 0 and spread <= math.pi, "arc spread must be in (0, pi] to stay convex")
    backOffset = backOffset or 0
    offsetX = offsetX or 0
    offsetY = offsetY or 0

    local centerAngle = math.atan2(dirY, dirX)
    local startAngle = centerAngle - spread / 2
    local step = spread / (ARC_POINTS - 1)

    local vertices = { offsetX - dirX * backOffset, offsetY - dirY * backOffset }
    for i = 0, ARC_POINTS - 1 do
        local angle = startAngle + step * i
        table.insert(vertices, offsetX + math.cos(angle) * radius)
        table.insert(vertices, offsetY + math.sin(angle) * radius)
    end

    return love.physics.newPolygonShape(vertices)
end

return shapes
