---Damageable behavior: attaches a `HurtBox`, tracks HP, flashes on hit, spawns optional chip
---debris on partial hits, and emits break debris/cargo while optionally persisting defeat.
---@class HuskDamageableConfig
---@field hp? number Current / starting hit points. Defaults to `maxHp` or 1.
---@field maxHp? number Maximum hit points. Defaults to `hp` or 1.
---@field persist? boolean Persist defeat in `Save` `"defeated"` keyed by `husk.uid`.
---@field chip? string|HuskCargoEntry|HuskCargoEntry[] Debris spawned on a non-lethal hit.
---@field debris? string|HuskCargoEntry|HuskCargoEntry[] Debris spawned when destroyed.
---@field cargo? string|HuskCargoEntry|HuskCargoEntry[] Cargo spawned when destroyed.
---@field hurtbox? HurtBoxConfig Optional hurtbox config when no `HuskDef.hurtbox` was attached.
---@field radius? number Hurtbox radius when `hurtbox` is omitted.
---@field offsetX? number Hurtbox horizontal offset when `hurtbox` is omitted.
---@field offsetY? number Hurtbox vertical offset when `hurtbox` is omitted.
---@field damageTypes? string[] Accepted damage types when `hurtbox` is omitted.
---@field knockbackScale? number Incoming knockback multiplier when `hurtbox` is omitted.
---@field flashDuration? number Seconds to flash on hit. Defaults to 0.175.

---@class HuskDamageableBehavior
---@field husk Husk Owning Husk.
---@field config HuskDamageableConfig Behavior config.
---@field ctx HuskBehaviorContext Runtime callbacks.
---@field hp number Current hit points.
---@field maxHp number Maximum hit points.
---@field hurtbox? HurtBox Attached hurtbox, if any.
---@field destroyed boolean Whether this prop has already been destroyed.
---@field canTakeDamage fun(self: HuskDamageableBehavior): boolean
---@field hurt fun(self: HuskDamageableBehavior, hit: DamageHit): nil
---@field destroy fun(self: HuskDamageableBehavior): nil

local Damageable = {}

local HIT_FLASH_DURATION = 0.175

---Create a damageable behavior for `husk`.
---@param husk Husk
---@param config HuskDamageableConfig
---@param ctx HuskBehaviorContext
---@return HuskDamageableBehavior
function Damageable.new(husk, config, ctx)
    local cfg = config or {}
    local hp = cfg.hp or cfg.maxHp or 1
    local maxHp = math.max(cfg.maxHp or hp, hp)
    local self = {
        husk = husk,
        config = cfg,
        ctx = ctx or {},
        maxHp = maxHp,
        hp = hp,
        hurtbox = nil,
        destroyed = false,
    }

    ---Return whether this prop can still take damage.
    ---@return boolean
    function self:canTakeDamage()
        return not self.destroyed and self.hp > 0 and not self.husk:isRemoved()
    end

    ---Apply a landed hit, emitting transient chips/debris and non-transient cargo on destruction.
    ---@param hit DamageHit
    ---@return nil
    function self:hurt(hit)
        if not self:canTakeDamage() then
            return
        end
        self.husk:flash(cfg.flashDuration or HIT_FLASH_DURATION)
        self.hp = self.hp - (hit.damage or 1)
        if self.hp > 0 then
            self.husk:emitCargo(cfg.chip, { transient = true }, self.ctx)
            return
        end

        self.hp = 0
        self.destroyed = true
        if cfg.persist and self.husk.uid then
            Save.setState("defeated", self.husk.uid, true)
        end
        self.husk:emitCargo(cfg.debris, { transient = true }, self.ctx)
        self.husk:emitCargo(cfg.cargo, { transient = false }, self.ctx)
        self.husk:markForRemoval()
    end

    ---Destroy this behavior's hurtbox fixture before the body is destroyed.
    ---@return nil
    function self:destroy()
        self.husk:destroyHurtbox(self.hurtbox)
        self.hurtbox = nil
    end

    if cfg.persist and husk.uid and Save.getState("defeated", husk.uid) then
        self.hp = 0
        self.destroyed = true
        husk:markForRemoval()
        ---@cast self HuskDamageableBehavior
        return self
    end

    self.hurtbox = husk:ensureHurtbox(cfg)

    ---@cast self HuskDamageableBehavior
    return self
end

return Damageable
