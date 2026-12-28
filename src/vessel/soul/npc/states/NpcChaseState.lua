local BaseState = require("src.state.BaseState")

---Chase state for Npc entities.
---@class NpcChaseState : BaseState
---@field npc Npc
---@field stuckX number Position the Npc last made progress from.
---@field stuckY number
---@field stuckTimer number Seconds spent pushing without leaving `(stuckX, stuckY)`.
local NpcChaseState = {}
NpcChaseState.__index = NpcChaseState
setmetatable(NpcChaseState, { __index = BaseState })

NpcChaseState.STATE_NAME = "chase"

-- Pushing this long within this radius counts as stuck.
local STUCK_DURATION = 0.4
local STUCK_RADIUS = 4
-- Long enough to walk around the jam, short enough to retry once it clears.
local STUCK_NODE_DURATION = 2
-- Gap at which the chaser is considered pressed against its target rather than stuck.
local TARGET_CONTACT_GAP = 2

---Called when this state becomes active.
---@param opts? table Optional options.
---@return nil
function NpcChaseState:enterState(opts)
    self.npc:setIsAnimating(true)
    self.npc:refreshAnimation()
    self:resetStuck()
end

---Forget jams from this chase so they cannot make home or a later target look unreachable.
---@return nil
function NpcChaseState:exitState()
    if self.npc.ai then
        self.npc.ai.navBlocked = nil
    end
end

---Restart stuck detection from the current position.
---@return nil
function NpcChaseState:resetStuck()
    self.stuckX, self.stuckY = self.npc:getPosition()
    self.stuckTimer = 0
end

---Return whether the Npc is close enough to be pressing against its chase target.
---@return boolean
function NpcChaseState:isTouchingTarget()
    local npc, target = self.npc, self.npc.ai.chaseTarget
    if not target or math.abs((npc.elevation or 0) - (target.elevation or 0)) > STEP_UP then
        return false
    end
    local contact = (npc.colliderWidth + target.colliderWidth) / 2 + TARGET_CONTACT_GAP
    return Util.distanceSquared(npc.x, npc.y, target.x, target.y) <= contact * contact
end

---Advance movement while this state is active.
---@param dt number Delta time in seconds
---@return nil
function NpcChaseState:update(dt)
    if self.npc:canDetectChaseTarget(true) then
        self.npc:aimAtChaseTarget()
        local isMoving = self.npc.ai.moveDirX ~= 0 or self.npc.ai.moveDirY ~= 0
        self.npc:setIsAnimating(isMoving)
        self.npc:refreshAnimation()
    else
        self.npc:clearNavPath()
        self.npc:changeState(NpcReturnState.STATE_NAME)
        return
    end

    local vx, vy = self.npc:getLinearVelocity()
    local currentSpeed = math.sqrt(vx * vx + vy * vy)
    local maxSpeed = self.npc:getEffectiveSpeed()

    if currentSpeed < maxSpeed then
        local force = self.npc.ai.chaseForce or 80
        local fx = self.npc.ai.moveDirX * force
        local fy = self.npc.ai.moveDirY * force
        self.npc.collider.body:applyForce(fx, fy)
    end
end

---Replan around whatever is ahead after pushing against it without progress.
---@param dt number Delta time in seconds
---@return nil
function NpcChaseState:postPhysicsUpdate(dt)
    local npc = self.npc
    local isPushing = npc.ai.moveDirX ~= 0 or npc.ai.moveDirY ~= 0
    local movedSq = Util.distanceSquared(npc.x, npc.y, self.stuckX, self.stuckY)
    if not isPushing or movedSq > STUCK_RADIUS * STUCK_RADIUS or self:isTouchingTarget() then
        self:resetStuck()
        return
    end

    self.stuckTimer = self.stuckTimer + dt
    if self.stuckTimer >= STUCK_DURATION then
        npc:avoidNavNodeAhead(STUCK_NODE_DURATION)
        self:resetStuck()
    end
end

---Create a new NpcChaseState
---@param npc Npc
---@return NpcChaseState
function NpcChaseState.new(npc)
    local self = BaseState.new(NpcChaseState)
    self.stateName = NpcChaseState.STATE_NAME
    self.npc = npc
    self.stuckX, self.stuckY = 0, 0
    self.stuckTimer = 0
    return self
end

return NpcChaseState
