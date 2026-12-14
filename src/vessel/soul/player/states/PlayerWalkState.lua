local BaseState = require("src.state.BaseState")

---Walking state for the player character.
---@class PlayerWalkState : BaseState
---@field player Player
local PlayerWalkState = {}
PlayerWalkState.__index = PlayerWalkState
setmetatable(PlayerWalkState, { __index = BaseState })

PlayerWalkState.STATE_NAME = "walk"
-- attacks start immediately from this state instead of being buffered
PlayerWalkState.ACCEPTS_ACTIONS = true

---Called when this state becomes active.
---@param opts? table Optional options.
---@return nil
function PlayerWalkState:enterState(opts)
    self.player:refreshMovementPose(true)
end

---Update player movement from the current input state.
---@param dt number Delta time in seconds
---@return nil
function PlayerWalkState:update(dt)
    if self.player:performBufferedAction() then
        return
    end

    if not self.player:steerMovement(dt) then
        self.player:changeState(PlayerIdleState.STATE_NAME)
    end
end

---Refresh the walk, airborne, or landing pose once physics has resolved ground height.
---@param dt number Delta time in seconds
---@return nil
function PlayerWalkState:postPhysicsUpdate(dt)
    self.player:refreshMovementPose(true)
end

---Create a new PlayerWalkState
---@param player Player
---@return PlayerWalkState
function PlayerWalkState.new(player)
    local self = BaseState.new(PlayerWalkState)
    self.stateName = PlayerWalkState.STATE_NAME
    self.player = player
    return self
end

return PlayerWalkState
