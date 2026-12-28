---Switch behavior: derives state from its linked trigger (or `Save` `"levers"` when unlinked),
---swaps sprites on trigger changes, supports toggle/once modes and optional `hitOnce` hurt activation.
---@class HuskSwitchConfig
---@field offSpriteKey? string Sprite key in `GArt` shown while off.
---@field onSpriteKey? string Sprite key in `GArt` shown while on.
---@field mode? "toggle"|"once" Activation mode. Defaults to `"toggle"`.
---@field hitActivates? boolean When true, discrete (`hitOnce`) attacks flip/activate the switch too.
---@field hurtbox? HurtBoxConfig Optional hurtbox config used when `hitActivates` is true.
---@field radius? number Hurtbox radius when `hitActivates` is true and `hurtbox` is omitted.
---@field offsetX? number Hurtbox horizontal offset when `hitActivates` is true and `hurtbox` is omitted.
---@field offsetY? number Hurtbox vertical offset when `hitActivates` is true and `hurtbox` is omitted.
---@field damageTypes? string[] Accepted damage types when `hitActivates` is true and `hurtbox` is omitted.
---@field triggerId? string Linked trigger ID. Defaults to `trigger` alias or `husk.uid`.
---@field trigger? string Per-instance props alias for `triggerId`.

---@class HuskSwitchBehavior
---@field husk Husk Owning Husk.
---@field config HuskSwitchConfig Behavior config.
---@field ctx HuskBehaviorContext Runtime callbacks.
---@field on boolean Current switch state (synced with `triggerId` when linked).
---@field triggerId? string Linked trigger ID.
---@field mode "toggle"|"once" Activation mode.
---@field hurtbox? HurtBox Attached hurtbox when `hitActivates` created one.
---@field setOn fun(self: HuskSwitchBehavior, on: boolean): nil
---@field onTriggerChanged fun(self: HuskSwitchBehavior, triggerIdOrOn: string|boolean, on?: boolean): nil
---@field canInteract fun(self: HuskSwitchBehavior, interactor?: Vessel): boolean
---@field interact fun(self: HuskSwitchBehavior, interactor?: Vessel): nil
---@field canTakeDamage fun(self: HuskSwitchBehavior): boolean
---@field hurt fun(self: HuskSwitchBehavior, hit: DamageHit): nil
---@field destroy fun(self: HuskSwitchBehavior): nil

local Switch = {}

local HIT_FLASH_DURATION = 0.175

---Create a switch behavior for `husk`.
---@param husk Husk
---@param config HuskSwitchConfig
---@param ctx HuskBehaviorContext
---@return HuskSwitchBehavior
function Switch.new(husk, config, ctx)
    local cfg = config or {}
    local mode = cfg.mode or "toggle"
    assert(mode == "toggle" or mode == "once", "Unknown Husk switch mode: " .. tostring(mode))
    local triggerId = cfg.triggerId or cfg.trigger or husk.uid
    local self = {
        husk = husk,
        config = cfg,
        ctx = ctx or {},
        on = false,
        triggerId = triggerId,
        mode = mode,
        hurtbox = nil,
    }

    if triggerId then
        local getTrigger = self.ctx.getTrigger or Triggers.isSet
        self.on = getTrigger(triggerId) == true
    elseif husk.uid then
        self.on = Save.getState("levers", husk.uid) == true
    end

    ---Swap between the configured off/on sprites for the current state.
    ---@return nil
    local function applySprite()
        local key = self.on and cfg.onSpriteKey or cfg.offSpriteKey
        if key then
            husk.spriteSheet = assert(GArt[key], "Missing switch sprite in GArt: " .. key)
        end
    end

    ---Apply a new switch state, updating the linked trigger (or `"levers"` when unlinked).
    ---@param on boolean
    ---@return nil
    function self:setOn(on)
        self.on = on == true
        applySprite()
        if self.triggerId then
            local setTrigger = self.ctx.setTrigger or Triggers.set
            setTrigger(self.triggerId, self.on)
        elseif husk.uid then
            Save.setState("levers", husk.uid, self.on)
        end
    end

    ---Keep this switch's visual state synced when its linked trigger changes externally.
    ---@param triggerIdOrOn string|boolean
    ---@param on? boolean
    ---@return nil
    function self:onTriggerChanged(triggerIdOrOn, on)
        if not self.triggerId then
            return
        end
        local nextState
        if type(triggerIdOrOn) == "boolean" then
            nextState = triggerIdOrOn
        else
            if triggerIdOrOn ~= self.triggerId then
                return
            end
            nextState = on == true
        end
        if self.on ~= nextState then
            self.on = nextState
            applySprite()
        end
    end

    ---Return whether this switch can be used by interaction.
    ---@param _interactor? Vessel
    ---@return boolean
    function self:canInteract(_interactor)
        if self.husk:isRemoved() then
            return false
        end
        return not (self.mode == "once" and self.on)
    end

    ---Flip (toggle) or activate (once) this switch.
    ---@param interactor? Vessel
    ---@return nil
    function self:interact(interactor)
        if not self:canInteract(interactor) then
            return
        end
        if self.mode == "once" then
            self:setOn(true)
        else
            self:setOn(not self.on)
        end
    end

    ---Return whether this switch currently accepts combat hits.
    ---@return boolean
    function self:canTakeDamage()
        if not cfg.hitActivates or self.husk:isRemoved() then
            return false
        end
        return not (self.mode == "once" and self.on)
    end

    ---React to a discrete (`hitOnce`) attack when `hitActivates` is enabled.
    ---Continuous contact hitboxes (e.g. a wandering enemy body) are ignored so switches never jitter per frame.
    ---@param hit DamageHit
    ---@return nil
    function self:hurt(hit)
        if not self:canTakeDamage() then
            return
        end
        if hit and hit.hitbox and not hit.hitbox.hitOnce then
            return
        end
        self.husk:flash(HIT_FLASH_DURATION)
        if self.mode == "once" then
            self:setOn(true)
        else
            self:setOn(not self.on)
        end
    end

    ---Destroy the hurtbox fixture created by this switch, if any.
    ---@return nil
    function self:destroy()
        self.husk:destroyHurtbox(self.hurtbox)
        self.hurtbox = nil
    end

    if cfg.hitActivates and not husk.hurtbox then
        self.hurtbox = husk:ensureHurtbox(cfg)
    end

    applySprite()
    ---@cast self HuskSwitchBehavior
    return self
end

return Switch
