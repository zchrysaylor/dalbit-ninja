local BaseState = require("src.state.BaseState")

---@class PlayerHurtState : BaseState
---@field player Player
local PlayerHurtState = {}
PlayerHurtState.__index = PlayerHurtState
setmetatable(PlayerHurtState, { __index = BaseState })

PlayerHurtState.STATE_NAME = "hurt"

---Switch to the hurt pose on entering stun.
---@return nil
function PlayerHurtState:enterState()
    self.player:playPose("hurt")
end

---Transition the player to walk or idle state after stunTimer completes
---@param dt number Delta time in seconds
---@return nil
function PlayerHurtState:update(dt)
    if self.player.stunTimer <= 0 then
        self.player:returnToMovement()
    end
end

---Create a new PlayerHurtState
---@param player Player
---@return PlayerHurtState
function PlayerHurtState.new(player)
    local self = BaseState.new(PlayerHurtState)
    self.stateName = PlayerHurtState.STATE_NAME
    self.player = player
    return self
end

return PlayerHurtState
