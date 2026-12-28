local BaseState = require("src.state.BaseState")

---Wander state for Npc entities.
---@class NpcWanderState : BaseState
---@field npc Npc
---@field wanderBufferTimer number
---@field wanderTimer? number Optional max stroll time left before returning to idle.
---@field blockedFrames number
local NpcWanderState = {}
NpcWanderState.__index = NpcWanderState
setmetatable(NpcWanderState, { __index = BaseState })

NpcWanderState.STATE_NAME = "wander"

---Called when this state becomes active.
---@param opts? table Optional options.
---@return nil
function NpcWanderState:enterState(opts)
    self.npc:chooseWanderDirection()
    self.npc:setIsAnimating(true)
    self.npc:refreshAnimation()
    self.wanderBufferTimer = self.npc.ai.wanderBufferDuration
    self.wanderTimer = self.npc:getRandomWanderDuration()
    self.blockedFrames = 0
end

---Advance movement while this state is active.
---@param dt number Delta time in seconds
---@return nil
function NpcWanderState:update(dt)
    if self.npc:tryStartChase() then
        return
    end

    if self.wanderTimer then
        self.wanderTimer = self.wanderTimer - dt
        if self.wanderTimer <= 0 then
            self.npc:changeState(NpcIdleState.STATE_NAME)
            return
        end
    end

    local speed = self.npc:getEffectiveSpeed()
    local vx = self.npc.ai.moveDirX * speed
    local vy = self.npc.ai.moveDirY * speed
    local x, y = self.npc:getPosition()
    local nextX = x + vx * dt
    local nextY = y + vy * dt

    if self.wanderBufferTimer > 0 then
        self.wanderBufferTimer = self.wanderBufferTimer - dt
    elseif self.npc:isOutsideWanderRadius(nextX, nextY) then
        self.npc:changeState(NpcIdleState.STATE_NAME)
        return
    end

    self.npc:setLinearVelocity(vx, vy)
end

---Trigger idle state if Npc is blocked by another collider.
---@param dt number Delta time in seconds
---@return nil
function NpcWanderState:postPhysicsUpdate(dt)
    local isBlocked
    self.blockedFrames, isBlocked = self.npc:updateBlockedFrames(dt, self.blockedFrames)
    if isBlocked then
        self.npc:changeState(NpcIdleState.STATE_NAME)
        return
    end
end

---Create a new NpcWanderState
---@param npc Npc
---@return NpcWanderState
function NpcWanderState.new(npc)
    local self = BaseState.new(NpcWanderState)
    self.stateName = NpcWanderState.STATE_NAME
    self.npc = npc
    self.wanderBufferTimer = 0
    self.blockedFrames = 0
    return self
end

return NpcWanderState
