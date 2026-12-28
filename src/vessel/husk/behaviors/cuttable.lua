---Cuttable behavior: lightweight melee-only destructible that swaps to a stump or is removed,
---optionally dropping cargo.
---@class HuskCuttableConfig
---@field hp? number Starting hit points. Defaults to 1.
---@field maxHp? number Maximum hit points. Defaults to `hp`.
---@field cutSpriteKey? string Sprite key in `GArt` to remain as a cut stump instead of vanishing.
---@field cargo? string|HuskCargoEntry|HuskCargoEntry[] Optional cargo spawned when cut.
---@field debris? string|HuskCargoEntry|HuskCargoEntry[] Optional debris spawned when cut.
---@field hurtbox? HurtBoxConfig Optional hurtbox config when no `HuskDef.hurtbox` was attached.
---@field radius? number Hurtbox radius when `hurtbox` is omitted.
---@field offsetX? number Hurtbox horizontal offset when `hurtbox` is omitted.
---@field offsetY? number Hurtbox vertical offset when `hurtbox` is omitted.
---@field flashDuration? number Seconds to flash on hit. Defaults to 0.175.

---@class HuskCuttableBehavior
---@field husk Husk Owning Husk.
---@field config HuskCuttableConfig Behavior config.
---@field ctx HuskBehaviorContext Runtime callbacks.
---@field hp number Current hit points.
---@field maxHp number Maximum hit points.
---@field cut boolean Whether this prop has been cut.
---@field hurtbox? HurtBox Attached melee-only hurtbox.
---@field canTakeDamage fun(self: HuskCuttableBehavior): boolean
---@field hurt fun(self: HuskCuttableBehavior, hit: DamageHit): nil
---@field destroy fun(self: HuskCuttableBehavior): nil

local Cuttable = {}

local HIT_FLASH_DURATION = 0.175

---Create a cuttable behavior for `husk`.
---@param husk Husk
---@param config HuskCuttableConfig
---@param ctx HuskBehaviorContext
---@return HuskCuttableBehavior
function Cuttable.new(husk, config, ctx)
    local cfg = config or {}
    local hp = cfg.hp or cfg.maxHp or 1
    local maxHp = math.max(cfg.maxHp or hp, hp)
    local self = {
        husk = husk,
        config = cfg,
        ctx = ctx or {},
        maxHp = maxHp,
        hp = hp,
        cut = false,
        hurtbox = nil,
    }

    self.hurtbox = husk:ensureHurtbox(cfg, { Damage.TYPES.MELEE })

    ---Return whether this prop can still be cut.
    ---@return boolean
    function self:canTakeDamage()
        return not self.cut and self.hp > 0 and not self.husk:isRemoved()
    end

    ---Apply a melee hit, cutting the prop and emitting cargo/debris at zero HP.
    ---@param hit DamageHit
    ---@return nil
    function self:hurt(hit)
        if not self:canTakeDamage() then
            return
        end
        if hit.damageType and self.hurtbox and not self.hurtbox:acceptsType(hit.damageType) then
            return
        end
        self.husk:flash(cfg.flashDuration or HIT_FLASH_DURATION)
        self.hp = self.hp - (hit.damage or 1)
        if self.hp > 0 then
            return
        end

        self.hp = 0
        self.cut = true
        if self.hurtbox then
            self.hurtbox.damageable = false
        end
        self.husk:emitCargo(cfg.cargo, { transient = false }, self.ctx)
        self.husk:emitCargo(cfg.debris, { transient = true }, self.ctx)
        if cfg.cutSpriteKey then
            self.husk.spriteSheet =
                assert(GArt[cfg.cutSpriteKey], "Missing cuttable stump sprite in GArt: " .. cfg.cutSpriteKey)
        else
            self.husk:markForRemoval()
        end
    end

    ---Destroy this behavior's hurtbox fixture before the body is destroyed.
    ---@return nil
    function self:destroy()
        self.husk:destroyHurtbox(self.hurtbox)
        self.hurtbox = nil
    end

    ---@cast self HuskCuttableBehavior
    return self
end

return Cuttable
