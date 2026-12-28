local BaseState = require("src.state.BaseState")

---Return to home/wander radius state for Npc entities.
---@class NpcReturnState : BaseState
---@field npc Npc
---@field blockedFrames number
---@field recoveryTimer number
---@field isRecovering boolean
local NpcReturnState = {}
NpcReturnState.__index = NpcReturnState
setmetatable(NpcReturnState, { __index = BaseState })

NpcReturnState.STATE_NAME = "returnHome"
NpcReturnState.RECOVERY_DURATION = 0.35

---Called when this state becomes active.
---@param opts? table Optional options.
---@return nil
function NpcReturnState:enterState(opts)
    self.npc:setIsAnimating(true)
    self.npc:refreshAnimation()
    self.blockedFrames = 0
    self.recoveryTimer = 0
    self.isRecovering = false
end

---Pick a temporary sidestep vector so the npc can slide around an obstacle
---while still remaining committed to returning home.
---@return nil
function NpcReturnState:startRecovery()
    local x, y = self.npc:getPosition()
    local dx = self.npc.ai.homeX - x
    local dy = self.npc.ai.homeY - y
    local side = love.math.random(0, 1) == 0 and -1 or 1
    local recoveryDirX = -dy * side
    local recoveryDirY = dx * side

    if recoveryDirX == 0 and recoveryDirY == 0 then
        recoveryDirX = side
        recoveryDirY = 0
    end

    self.npc:setMoveVector(recoveryDirX, recoveryDirY)
    self.recoveryTimer = NpcReturnState.RECOVERY_DURATION
    self.isRecovering = true
    self.blockedFrames = 0
end

---Advance movement while this state is active.
---@param dt number Delta time in seconds
---@return nil
function NpcReturnState:update(dt)
    if self.npc:tryStartChase() then
        return
    end

    local x, y = self.npc:getPosition()

    if not self.npc:isOutsideWanderRadius(x, y) then
        self.npc:clearNavPath()
        self.npc:changeState(NpcWanderState.STATE_NAME)
        return
    end

    if self.isRecovering then
        self.recoveryTimer = self.recoveryTimer - dt
        if self.recoveryTimer <= 0 then
            self.recoveryTimer = 0
            self.isRecovering = false
        end
    else
        if not self.npc:aimAtReturnHome() then
            self.npc:changeState(NpcWanderState.STATE_NAME)
            return
        end
    end

    local speed = self.npc:getEffectiveSpeed()
    local vx = self.npc.ai.moveDirX * speed
    local vy = self.npc.ai.moveDirY * speed
    self.npc:setLinearVelocity(vx, vy)
end

---Trigger recovery movement if Npc is blocked while returning home.
---@param dt number Delta time in seconds
---@return nil
function NpcReturnState:postPhysicsUpdate(dt)
    if self.isRecovering then
        self.blockedFrames = 0
        return
    end

    local isBlocked
    self.blockedFrames, isBlocked = self.npc:updateBlockedFrames(dt, self.blockedFrames)
    if isBlocked then
        self:startRecovery()
        return
    end
end

---Create a new NpcReturnState
---@param npc Npc
---@return NpcReturnState
function NpcReturnState.new(npc)
    local self = BaseState.new(NpcReturnState)
    self.stateName = NpcReturnState.STATE_NAME
    self.npc = npc
    self.blockedFrames = 0
    self.recoveryTimer = 0
    self.isRecovering = false
    return self
end

return NpcReturnState
