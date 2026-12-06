local BaseState = require("src.state.BaseState")

---@class NpcHurtStateOpts
---@field duration number Seconds the stun or nudge lasts.
---@field hopHeight? number Optional peak parabolic hop height in pixels (used for friendly nudges).
---@field startZ? number Starting vertical height in pixels when re-entering mid-hop.
---@field faceX? number Optional world X to turn toward once the slide finishes.
---@field faceY? number Optional world Y to turn toward once the slide finishes.

---Stun after taking a hit (or brief push reaction after a non-damageable nudge): AI is suspended so
---the push velocity plays out instead of being overwritten by wander/return movement. When it ends
---the Npc lands, stops dead, optionally turns toward the source, and resumes chasing or idling.
---Its contact hitbox is harmless meanwhile (see `Npc:canDealDamage`).
---@class NpcHurtState : BaseState
---@field npc Npc
---@field stunTimer number Seconds of stun left.
---@field totalDuration number Initial duration for normalizing the optional hop arc.
---@field hopHeight number Midpoint hop height in pixels (0 for no hop).
---@field startZ number Starting vertical height in pixels for blending back-to-back hops.
---@field faceX? number Optional world X to turn toward when finishing.
---@field faceY? number Optional world Y to turn toward when finishing.
local NpcHurtState = {}
NpcHurtState.__index = NpcHurtState
setmetatable(NpcHurtState, { __index = BaseState })

NpcHurtState.STATE_NAME = "hurt"

---Start the stun or nudge reaction. Re-entering restarts the timer and continues from `startZ`.
---@param opts NpcHurtStateOpts
---@return nil
function NpcHurtState:enterState(opts)
    self.stunTimer = opts.duration
    self.totalDuration = opts.duration
    self.hopHeight = opts.hopHeight or 0
    self.startZ = opts.startZ or 0
    self.faceX = opts.faceX
    self.faceY = opts.faceY
    self.npc.z = self.startZ
    self.npc:setIsAnimating(false)
    self.npc:refreshAnimation()
end

---Ensure any active hop arc lands cleanly if this state is interrupted.
---@return nil
function NpcHurtState:exitState()
    self.npc.z = 0
end

---Count down the stun, update any hop arc, then stop the knockback and resume AI.
---@param dt number Delta time in seconds
---@return nil
function NpcHurtState:update(dt)
    self.stunTimer = self.stunTimer - dt
    if self.stunTimer > 0 then
        if (self.hopHeight > 0 or self.startZ > 0) and self.totalDuration > 0 then
            local progress = 1 - self.stunTimer / self.totalDuration
            local inv = 1 - progress
            self.npc.z = math.max(0, inv * (self.startZ * inv + (4 * self.hopHeight - self.startZ) * progress))
        end
        return
    end

    self.npc.z = 0
    self.npc:setLinearVelocity(0, 0)
    if self.faceX and self.faceY then
        self.npc:facePosition(self.faceX, self.faceY)
    end
    if not self.npc:tryStartChase() then
        self.npc:changeState(NpcIdleState.STATE_NAME)
    end
end

---Create a new NpcHurtState
---@param npc Npc
---@return NpcHurtState
function NpcHurtState.new(npc)
    local self = BaseState.new(NpcHurtState)
    self.stateName = NpcHurtState.STATE_NAME
    self.npc = npc
    self.stunTimer = 0
    self.totalDuration = 0
    self.hopHeight = 0
    self.startZ = 0
    return self
end

return NpcHurtState
