local BaseState = require("src.state.BaseState")

---Chase state for Npc entities.
---@class NpcChaseState : BaseState
---@field npc Npc
local NpcChaseState = {}
NpcChaseState.__index = NpcChaseState
setmetatable(NpcChaseState, { __index = BaseState })

NpcChaseState.STATE_NAME = "chase"

---Called when this state becomes active.
---@param opts? table Optional options.
---@return nil
function NpcChaseState:enterState(opts)
    self.npc:setIsAnimating(true)
    self.npc:refreshAnimation()
end

---Advance movement while this state is active.
---@param dt number Delta time in seconds
---@return nil
function NpcChaseState:update(dt)
    if self.npc:canDetectChaseTarget(true) then
        self.npc:aimAtChaseTarget()
    else
        self.npc:clearNavPath()
        self.npc:changeState(NpcReturnState.STATE_NAME)
        return
    end

    local vx, vy = self.npc:getLinearVelocity()
    local currentSpeed = math.sqrt(vx * vx + vy * vy)
    local maxSpeed = self.npc.speed

    if currentSpeed < maxSpeed then
        local force = self.npc.ai.chaseForce or 80
        local fx = self.npc.ai.moveDirX * force
        local fy = self.npc.ai.moveDirY * force
        self.npc.collider.body:applyForce(fx, fy)
    end
end

---Create a new NpcChaseState
---@param npc Npc
---@return NpcChaseState
function NpcChaseState.new(npc)
    local self = BaseState.new(NpcChaseState)
    self.stateName = NpcChaseState.STATE_NAME
    self.npc = npc
    return self
end

return NpcChaseState
