local BaseState = require("src.state.BaseState")

---Idle state for the player character.
---@class PlayerIdleState : BaseState
---@field player Player
local PlayerIdleState = {}
PlayerIdleState.__index = PlayerIdleState
setmetatable(PlayerIdleState, { __index = BaseState })

PlayerIdleState.STATE_NAME = "idle"
-- attacks start immediately from this state instead of being buffered
PlayerIdleState.ACCEPTS_ACTIONS = true

---Called when this state becomes active.
---Clears transient movement input while preserving persisted facing.
---@param opts? table Optional options.
---@return nil
function PlayerIdleState:enterState(opts)
    self.player.dirX = 0
    self.player.dirY = 0
    self.player:refreshMovementPose(false)
end

---Finish slowing down or start walking as soon as directional input is pressed.
---@param dt number Delta time in seconds
---@return nil
function PlayerIdleState:update(dt)
    if self.player:performBufferedAction() then
        return
    end

    if self.player:steerMovement(dt) then
        self.player:changeState(PlayerWalkState.STATE_NAME)
    end
end

---Refresh the idle, airborne, or landing pose once physics has resolved ground height.
---@param dt number Delta time in seconds
---@return nil
function PlayerIdleState:postPhysicsUpdate(dt)
    self.player:refreshMovementPose(false)
end

---Create a new PlayerIdleState
---@param player Player
---@return PlayerIdleState
function PlayerIdleState.new(player)
    local self = BaseState.new(PlayerIdleState)
    self.stateName = PlayerIdleState.STATE_NAME
    self.player = player
    return self
end

return PlayerIdleState
