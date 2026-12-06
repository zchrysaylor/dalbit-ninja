local BaseState = require("src.state.BaseState")

---Idle state for Npc entities.
---@class NpcIdleState : BaseState
---@field npc Npc
---@field idleTimer number
local NpcIdleState = {}
NpcIdleState.__index = NpcIdleState
setmetatable(NpcIdleState, { __index = BaseState })

NpcIdleState.STATE_NAME = "idle"

---Called when this state becomes active.
---@param opts? table Optional options.
---@return nil
function NpcIdleState:enterState(opts)
    self.npc:setLinearVelocity(0, 0)
    self.npc:setIsAnimating(false)
    self.npc:refreshAnimation()

    if not self.npc:hasAI() then
        return
    end

    self.idleTimer = self.npc:getRandomIdleDuration()
end

---Advance idle timing and transition AI npcs into chase, returnHome (when displaced outside their
---wander zone), or wander.
---@param dt number Delta time in seconds
---@return nil
function NpcIdleState:update(dt)
    if not self.npc:hasAI() then
        return
    end

    if self.npc:tryStartChase() then
        return
    end

    if self.idleTimer > 0 then
        self.idleTimer = self.idleTimer - dt
    else
        local x, y = self.npc:getPosition()
        if self.npc:isOutsideWanderRadius(x, y) then
            self.npc:changeState(NpcReturnState.STATE_NAME)
        else
            self.npc:changeState(NpcWanderState.STATE_NAME)
        end
        return
    end
end

---Create a new NpcIdleState
---@param npc Npc
---@return NpcIdleState
function NpcIdleState.new(npc)
    local self = BaseState.new(NpcIdleState)
    self.stateName = NpcIdleState.STATE_NAME
    self.npc = npc
    self.idleTimer = 0
    return self
end

return NpcIdleState
