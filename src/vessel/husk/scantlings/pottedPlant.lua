---Scantling for an off-grid potted plant Husk with a base-only collider so actors can walk behind its leaves.
---@class PottedPlantScantling : HuskScantling
local pottedPlant = {}

local SPRITE_WIDTH = 24
local SPRITE_HEIGHT = 24
local COLLIDER_WIDTH = 12
local COLLIDER_HEIGHT = 8
local ORIGIN_X = 12
local ORIGIN_Y = 19

---Spawn a potted plant Husk from a ground-contact point (`obj.x, obj.y` marks the base's sort baseline).
---@param ctx HuskSpawnContext Shared spawn dependencies.
---@param obj HuskMapObject Map object whose `(x, y)` is the ground-contact anchor.
---@return Husk husk The spawned Husk.
function pottedPlant.spawn(ctx, obj)
    return Husk.new({
        x = obj.x,
        y = obj.y - COLLIDER_HEIGHT / 2,
        width = SPRITE_WIDTH,
        height = SPRITE_HEIGHT,
        colliderWidth = COLLIDER_WIDTH,
        colliderHeight = COLLIDER_HEIGHT,
        originX = ORIGIN_X,
        originY = ORIGIN_Y,
        spriteSheet = GArt["potted-plant"],
        shadow = {
            sprite = GArt["shadow-large"],
            offsetY = 3,
        },
        physics = ctx.physics,
    })
end

return pottedPlant
