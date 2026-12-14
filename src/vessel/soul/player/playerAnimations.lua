---Player sprite sheet layout, pose definitions, and visual geometry defaults.
---Kept alongside `Player` so sprite-sheet-coupled constants live in one place.

---@alias PlayerPose "idle"|"stop"|"walk"|"jump"|"flip"|"fall"|"landStep"|"hurt"|"windup"|"swing"|"backswing"|"recover"|"throw"

---@class PlayerAnimations
---@field front table<PlayerPose, any> Poses facing toward the camera.
---@field back table<PlayerPose, any> Poses facing away from the camera.
---@field current any Active anim8 animation.
---@field pose PlayerPose
---@field left boolean

local playerAnimations = {}

---Sprite frame geometry and transparent margins shared by all poses and their horizontal mirrors.
playerAnimations.SPRITE = {
    width = 24,
    height = 24,
    originX = 12,
    originY = 19,
    -- All poses and their mirrors fit inside x=2..21, y=5..22 of each 24 px cell.
    occlusionInsets = { left = 2, top = 5, right = 2, bottom = 1 },
}

---Per-pose unscaled vertical draw offsets in pixels (e.g. centering the tucked roll on the jump arc).
---@type table<PlayerPose, number>
playerAnimations.POSE_DRAW_OFFSET_Y = {
    flip = -2,
}

---Build one 5-row view (drawn facing right) starting at row `offset`.
---@param grid any Anim8 grid.
---@param offset integer Row offset (0 = front, 5 = back).
---@return table<PlayerPose, any>
local function createView(grid, offset)
    return {
        idle = Anim8.newAnimation(grid(1, offset + 1), 1),
        -- Both landings bend, stand and settle. Include idle before stepping back into a walk.
        stop = Anim8.newAnimation(grid("3-2", offset + 1), { 0.2, 0.16 }, "pauseAtEnd"),
        landStep = Anim8.newAnimation(grid("3-1", offset + 1), 0.04, "pauseAtEnd"),
        walk = Anim8.newAnimation(grid("1-6", offset + 2), 0.12),
        flip = Anim8.newAnimation(grid("2-4", offset + 3), 0.08, "pauseAtEnd"),
        hurt = Anim8.newAnimation(grid(5, offset + 3), 1),
        windup = Anim8.newAnimation(grid(1, offset + 4), 1),
        swing = Anim8.newAnimation(grid(2, offset + 4), 1),
        recover = Anim8.newAnimation(grid(3, offset + 4), 1),
        backswing = Anim8.newAnimation(grid(4, offset + 4), 1),
        throw = Anim8.newAnimation(grid("4-3", offset + 4), 0.1, "pauseAtEnd"),
        jump = Anim8.newAnimation(grid(1, offset + 5), 1),
        fall = Anim8.newAnimation(grid("2-3", offset + 5), 0.08, "pauseAtEnd"),
    }
end

---Build the anim8 grid and front/back pose tables for a player sprite sheet.
---@param spriteSheet love.Image
---@param width integer
---@param height integer
---@return any grid
---@return PlayerAnimations animations
function playerAnimations.create(spriteSheet, width, height)
    local grid = Anim8.newGrid(width, height, spriteSheet:getDimensions())
    local animations = {
        front = createView(grid, 0),
        back = createView(grid, 5),
        left = false,
    }
    return grid, animations
end

return playerAnimations
