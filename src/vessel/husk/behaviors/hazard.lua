---Hazard behavior: attaches a damage hitbox with an optional active/idle cycle and trigger gating.
---@class HuskHazardConfig
---@field damageSource? DamageSourceConfig Damage dealt while active. Defaults to 1 environment damage.
---@field radius? number Hitbox radius in pixels. Defaults to 8.
---@field offsetX? number Hitbox horizontal offset from the body center.
---@field offsetY? number Hitbox vertical offset from the body center.
---@field activeDuration? number Seconds active per cycle. Defaults to 0.5.
---@field idleDuration? number Seconds idle per cycle. `0` (default) keeps it always active.
---@field requireTrigger? string Optional trigger ID (prefix `"!"` to invert) required to arm this hazard.
---@field hitOnce? boolean Hit each target at most once over the hitbox lifetime.
---@field repeatInterval? number Seconds between repeated hits on the same target. Defaults to 0.5.
---@field requiresLineOfSight? boolean Whether static geometry blocks the hitbox.
---@field team? string Optional hitbox team override.

---@class HuskHazardBehavior
---@field husk Husk Owning Husk.
---@field config HuskHazardConfig Behavior config.
---@field ctx HuskBehaviorContext Runtime callbacks.
---@field hitbox? Hitbox Active damage hitbox.
---@field active boolean Whether the current cycle phase is active.
---@field armed boolean Whether trigger gating currently allows damage.
---@field timer number Seconds left in the current phase.
---@field requireTrigger? string Trigger ID required to arm this hazard.
---@field triggerInverted boolean Whether the required trigger condition is inverted.
---@field canDealDamage fun(self: HuskHazardBehavior): boolean
---@field update fun(self: HuskHazardBehavior, dt: number): nil
---@field onTriggerChanged fun(self: HuskHazardBehavior, triggerIdOrOn: string|boolean, on?: boolean): nil
---@field destroy fun(self: HuskHazardBehavior): nil

local Hazard = {}

---Create a hazard behavior for `husk`.
---@param husk Husk
---@param config HuskHazardConfig
---@param ctx HuskBehaviorContext
---@return HuskHazardBehavior
function Hazard.new(husk, config, ctx)
    local cfg = config or {}
    local triggerId, inverted = cfg.requireTrigger, false
    if triggerId and triggerId:sub(1, 1) == "!" then
        triggerId = triggerId:sub(2)
        inverted = true
    end
    if triggerId == "" then
        triggerId = nil
    end

    local activeDuration = math.max(0.001, cfg.activeDuration or 0.5)
    local idleDuration = math.max(0, cfg.idleDuration or 0)
    local self = {
        husk = husk,
        config = cfg,
        ctx = ctx or {},
        hitbox = nil,
        active = true,
        armed = true,
        timer = activeDuration,
        requireTrigger = triggerId,
        triggerInverted = inverted,
    }

    if triggerId then
        local getTrigger = self.ctx.getTrigger or Triggers.isSet
        local state = getTrigger(triggerId) == true
        self.armed = state ~= inverted
    end

    if husk.collider and not husk.collider:isDestroyed() then
        local defaultRepeat = cfg.hitOnce and nil or 0.5
        self.hitbox = Hitbox.new(husk, {
            radius = cfg.radius or 8,
            offsetX = cfg.offsetX,
            offsetY = cfg.offsetY,
            damageSource = cfg.damageSource or { type = Damage.TYPES.ENVIRONMENT, amount = 1, hitstopDuration = 0 },
            team = cfg.team,
            hitOnce = cfg.hitOnce,
            repeatInterval = cfg.repeatInterval ~= nil and cfg.repeatInterval or defaultRepeat,
            requiresLineOfSight = cfg.requiresLineOfSight,
        })
    end

    ---Return whether this hazard may currently deal damage.
    ---@return boolean
    function self:canDealDamage()
        return not self.husk:isRemoved() and self.active and self.armed
    end

    ---Advance the active/idle phase timer and per-target repeat cooldowns.
    ---@param dt number Delta time in seconds.
    ---@return nil
    function self:update(dt)
        if dt <= 0 then
            return
        end
        if self.hitbox then
            self.hitbox:tickCooldowns(dt)
        end
        if idleDuration <= 0 then
            self.active = true
            return
        end
        self.timer = self.timer - dt
        while self.timer <= 0 do
            if self.active then
                self.active = false
                self.timer = self.timer + idleDuration
            else
                self.active = true
                self.timer = self.timer + activeDuration
            end
        end
    end

    ---Update the trigger-gated armed state.
    ---Accepts either `(triggerId, on)` (ignoring unrelated IDs) or `(on)` for direct toggling.
    ---@param triggerIdOrOn string|boolean Trigger ID, or new trigger boolean value.
    ---@param on? boolean New trigger value when `triggerIdOrOn` is a trigger ID.
    ---@return nil
    function self:onTriggerChanged(triggerIdOrOn, on)
        if not self.requireTrigger then
            return
        end
        local state
        if type(triggerIdOrOn) == "boolean" then
            state = triggerIdOrOn
        else
            if triggerIdOrOn ~= self.requireTrigger then
                return
            end
            state = on == true
        end
        self.armed = state ~= self.triggerInverted
    end

    ---Destroy the hazard hitbox fixture.
    ---@return nil
    function self:destroy()
        if self.hitbox then
            self.hitbox:destroy()
            self.hitbox = nil
        end
    end

    ---@cast self HuskHazardBehavior
    return self
end

return Hazard
