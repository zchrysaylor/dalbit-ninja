local BaseState = require("src.state.BaseState")

---@class NpcHurtStateOpts
---@field duration number Seconds the stun lasts.

---Stun after taking a hit: AI is suspended so the knockback velocity plays out instead of being
---overwritten by wander/return movement. When the stun ends the Npc stops dead and resumes chasing
---(if it detects its target) or idling.
---Its contact hitbox is harmless meanwhile (see `Npc:canDealDamage`).
---@class NpcHurtState : BaseState
---@field stateName string
---@field npc Npc
---@field stunTimer number Seconds of stun left.
local NpcHurtState = {}
NpcHurtState.__index = NpcHurtState
setmetatable(NpcHurtState, { __index = BaseState })

NpcHurtState.STATE_NAME = "hurt"

---Start the stun. Re-entering (another hit mid-stun) restarts the timer.
---@param opts NpcHurtStateOpts
---@return nil
function NpcHurtState:enterState(opts)
    self.stunTimer = opts.duration
    self.npc:setIsAnimating(false)
    self.npc:refreshAnimation()
end

---Count down the stun, then stop the knockback and resume AI.
---@param dt number Delta time in seconds
---@return nil
function NpcHurtState:update(dt)
    self.stunTimer = self.stunTimer - dt
    if self.stunTimer > 0 then
        return
    end

    self.npc:setLinearVelocity(0, 0)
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
    return self
end

return NpcHurtState
