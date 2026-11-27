local Soul = require("src.vessel.soul.Soul")

---@class NpcAIConfig
---@field homeX number Home X position.
---@field homeY number Home Y position.
---@field type string AI behavior type.
---@field wanderRadius number Maximum wander distance.
---@field idleDurationMin number Minimum idle seconds.
---@field idleDurationMax? number Maximum idle seconds.
---@field wanderBufferDuration? number Pause before wandering.
---@field moveDirX? number Current X move direction.
---@field moveDirY? number Current Y move direction.
---@field detectionRadius? number Chase detection range.
---@field chaseTarget? Soul Soul to chase.
---@field chaseForce? number Chase movement force.

---@class NpcDef : SoulDef
---@field ai? NpcAIConfig Optional AI behavior.

---AI-driven Soul (Challacade's "NPC"/"Enemy"). Hostility is data on the scantling, not a subclass.
---@class Npc : Soul
---@field ai? NpcAIConfig Optional AI behavior.
local Npc = {}
Npc.__index = Npc
setmetatable(Npc, { __index = Soul })

local BLOCKED_MOVEMENT_FACTOR = 0.2
local BLOCKED_MIN_EXPECTED_DISTANCE = 0.01
local BLOCKED_FRAME_THRESHOLD = 3

---Build the state machine.
---Overrides Vessel:createStateMachine() to wire NPC AI states.
---@return nil
function Npc:createStateMachine()
    self.stateMachine = StateMachine.new({
        [NpcIdleState.STATE_NAME] = function()
            return NpcIdleState.new(self)
        end,
        [NpcWanderState.STATE_NAME] = function()
            return NpcWanderState.new(self)
        end,
        [NpcChaseState.STATE_NAME] = function()
            return NpcChaseState.new(self)
        end,
        [NpcReturnState.STATE_NAME] = function()
            return NpcReturnState.new(self)
        end,
    })
end

---Return whether this Npc has AI behavior configured.
---@return boolean
function Npc:hasAI()
    return self.ai ~= nil and self.ai.type ~= nil
end

---Return whether this Npc is using a specific AI behavior type.
---@param aiType string
---@return boolean
function Npc:hasAIType(aiType)
    return self:hasAI() and self.ai.type == aiType
end

---Return whether the given point would be outside the Npc's wander radius.
---@param x number
---@param y number
---@return boolean
function Npc:isOutsideWanderRadius(x, y)
    assert(self:hasAI(), "isOutsideWanderRadius called for non-AI npc")

    return Util.distanceSquared(x, y, self.ai.homeX, self.ai.homeY) > self.ai.wanderRadius * self.ai.wanderRadius
end

---Pick a random idle duration from AI config bounds.
---@return number
function Npc:getRandomIdleDuration()
    assert(self:hasAI(), "getRandomIdleDuration called for non-AI npc")

    local minDuration = self.ai.idleDurationMin
    local maxDuration = self.ai.idleDurationMax or minDuration
    if maxDuration < minDuration then
        minDuration, maxDuration = maxDuration, minDuration
    end

    return love.math.random() * (maxDuration - minDuration) + minDuration
end

---Set the AI movement vector and keep facing/animation in sync.
---@param dirX number
---@param dirY number
---@return nil
function Npc:setMoveVector(dirX, dirY)
    assert(self:hasAI(), "setMoveVector called for non-AI npc")

    local length = math.sqrt(dirX * dirX + dirY * dirY)
    if length == 0 then
        self.ai.moveDirX = 0
        self.ai.moveDirY = 0
        self:refreshAnimation()
        return
    end

    self.ai.moveDirX = dirX / length
    self.ai.moveDirY = dirY / length
    self:setFacingFromVector(self.ai.moveDirX, self.ai.moveDirY)

    self:refreshAnimation()
end

---Choose a new movement vector biased back toward the Npc's home.
---@return nil
function Npc:chooseWanderDirection()
    assert(self:hasAI(), "chooseWanderDirection called for non-AI npc")

    local x, y = self:getPosition()
    local dirX, dirY

    if x < self.ai.homeX and y < self.ai.homeY then
        dirX = 0
        dirY = 1
    elseif x > self.ai.homeX and y < self.ai.homeY then
        dirX = -1
        dirY = 0
    elseif x < self.ai.homeX and y > self.ai.homeY then
        dirX = 1
        dirY = 0
    else
        dirX = 0
        dirY = -1
    end

    local angle = (-math.pi / 2) * love.math.random()
    local cosAngle = math.cos(angle)
    local sinAngle = math.sin(angle)
    local rotatedDirX = dirX * cosAngle - dirY * sinAngle
    local rotatedDirY = dirX * sinAngle + dirY * cosAngle

    self:setMoveVector(rotatedDirX, rotatedDirY)
end

---Set the active chase target for this Npc.
---@param target? Soul
---@return nil
function Npc:setChaseTarget(target)
    assert(self:hasAI(), "setChaseTarget called for non-AI npc")
    self.ai.chaseTarget = target
end

---Return whether this Npc can currently detect its chase target.
---@return boolean
function Npc:canDetectChaseTarget()
    assert(self:hasAI(), "canDetectChaseTarget called for non-AI npc")

    local target = self.ai.chaseTarget
    if not target then
        return false
    end

    local npcX, npcY = self:getPosition()
    local targetX, targetY = target:getPosition()
    local detectionRadius = self.ai.detectionRadius or self.ai.wanderRadius

    return Util.distanceSquared(targetX, targetY, npcX, npcY) <= detectionRadius * detectionRadius
end

---Point this Npc toward its chase target and refresh its move vector.
---@return boolean
function Npc:aimAtChaseTarget()
    assert(self:hasAI(), "aimAtChaseTarget called for non-AI npc")

    local target = self.ai.chaseTarget
    if not target then
        self:setMoveVector(0, 0)
        return false
    end

    local npcX, npcY = self:getPosition()
    local targetX, targetY = target:getPosition()
    local dirX = targetX - npcX
    local dirY = targetY - npcY

    if dirX == 0 and dirY == 0 then
        self:setMoveVector(0, 0)
        return false
    end

    self:setMoveVector(dirX, dirY)
    return true
end

---Enter chase state if this Npc is a chase type and can detect its target.
---@return boolean True when the state changed.
function Npc:tryStartChase()
    if self:hasAIType("chase") and self:canDetectChaseTarget() then
        self:changeState(NpcChaseState.STATE_NAME)
        return true
    end

    return false
end

---Update blocked-frame count from post-physics movement and report when blocked.
---@param dt number Delta time in seconds
---@param blockedFrames number Current consecutive blocked-frame count
---@return number blockedFrames Updated consecutive blocked-frame count
---@return boolean isBlocked True when blocked long enough to trigger recovery behavior
function Npc:updateBlockedFrames(dt, blockedFrames)
    local movedX = self.x - self.previousX
    local movedY = self.y - self.previousY
    local movedDistanceSq = movedX * movedX + movedY * movedY
    local expectedDistance = math.max(self.speed * dt * BLOCKED_MOVEMENT_FACTOR, BLOCKED_MIN_EXPECTED_DISTANCE)
    local expectedDistanceSq = expectedDistance * expectedDistance

    if movedDistanceSq < expectedDistanceSq then
        blockedFrames = blockedFrames + 1
    else
        blockedFrames = 0
    end

    return blockedFrames, blockedFrames >= BLOCKED_FRAME_THRESHOLD
end

---Create a new Npc.
---@generic T : Npc
---@param def NpcDef
---@param subclass? T Metatable for subclass (defaults to Npc)
---@return T
function Npc.new(def, subclass)
    local self = Soul.new(def, subclass or Npc)

    self.ai = def.ai
    if self.ai then
        self.ai.moveDirX = self.ai.moveDirX or 0
        self.ai.moveDirY = self.ai.moveDirY or 0
        self.ai.wanderBufferDuration = self.ai.wanderBufferDuration or 0.2
    end

    self:changeState(NpcIdleState.STATE_NAME)

    return self
end

return Npc
