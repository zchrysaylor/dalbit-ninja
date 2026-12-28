---Slash arc reach and width: a convex wedge opening from the owner's body center.
---@class ArcShape
---@field radius number Reach from the body center to the arc edge.
---@field spread number Angle covered in radians, at most pi.
---@field backOffset? number Distance the wedge apex sits behind the body center.

---@class HitboxArcConfig : ArcShape
---@field dirX number Opening direction X component (normalized).
---@field dirY number Opening direction Y component (normalized).

---@class HitboxConfig
---@field radius? number Circle hit radius in pixels. Required unless `arc` is set.
---@field arc? HitboxArcConfig Use a slash arc instead of a circle.
---@field offsetX? number Horizontal offset from the owner's body center.
---@field offsetY? number Vertical offset from the owner's body center.
---@field damageSource DamageSourceConfig Damage dealt on hit.
---@field team? string Allegiance; defaults to the owner's team. No team damages every team.
---@field ignore? Vessel Entity this hitbox never damages (e.g. a projectile's thrower).
---@field hitOnce? boolean Hit each target at most once over this hitbox's lifetime; also gates nudging non-damageable hurtboxes.
---@field repeatInterval? number Optional per-target cooldown in seconds between repeated hits (ticked by `tickCooldowns`).
---@field requiresLineOfSight? boolean Whether static geometry between owner and target blocks the hit.
---@field onHit? fun(hitbox: Hitbox, target: Vessel) Called after damage is applied.

---Damage-dealing circle or slash-arc sensor attached to its owner's physics body.
---Overlaps with hurtboxes are recorded by `Combat` during the physics step and resolved after it.
---@class Hitbox
---@field owner Vessel Vessel whose body carries this hitbox.
---@field fixture love.Fixture Sensor fixture on the owner's body.
---@field damageSource DamageSource Damage dealt on hit.
---@field team? string Allegiance used for friendly-fire checks.
---@field ignore? Vessel Entity this hitbox never damages.
---@field hitOnce boolean Hit each target at most once over this hitbox's lifetime; also gates nudging non-damageable hurtboxes.
---@field repeatInterval? number Optional per-target cooldown in seconds between repeated hits.
---@field requiresLineOfSight boolean Whether static geometry between owner and target blocks the hit.
---@field onHit? fun(hitbox: Hitbox, target: Vessel) Called after damage is applied.
---@field hitTargets table<Vessel, boolean> Targets already damaged (tracked when hitOnce is set).
---@field targetCooldowns table<Vessel, number> Per-target repeat cooldowns (tracked when repeatInterval is set).
local Hitbox = {}
Hitbox.__index = Hitbox

---Return whether this hitbox's sensor fixture still exists.
---@return boolean
function Hitbox:isActive()
    return not self.fixture:isDestroyed()
end

---Return whether this hitbox may still damage the target under its hit-once and repeat-interval rules.
---@param target Vessel
---@return boolean
function Hitbox:canHitAgain(target)
    if self.hitOnce and self.hitTargets[target] then
        return false
    end
    if self.repeatInterval and (self.targetCooldowns[target] or 0) > 0 then
        return false
    end
    return true
end

---Advance per-target repeat cooldowns by `dt` seconds.
---@param dt number Delta time in seconds.
---@return nil
function Hitbox:tickCooldowns(dt)
    if not self.repeatInterval or dt <= 0 then
        return
    end
    for target, remaining in pairs(self.targetCooldowns) do
        local nextRemaining = remaining - dt
        if nextRemaining <= 0 then
            self.targetCooldowns[target] = nil
        else
            self.targetCooldowns[target] = nextRemaining
        end
    end
end

---Record a landed hit and notify the onHit callback.
---@param target Vessel
---@return nil
function Hitbox:recordHit(target)
    if self.hitOnce then
        self.hitTargets[target] = true
    end
    if self.repeatInterval then
        self.targetCooldowns[target] = self.repeatInterval
    end

    if self.onHit then
        self.onHit(self, target)
    end
end

---Remove this hitbox's sensor fixture from its owner's body.
---@return nil
function Hitbox:destroy()
    if self:isActive() then
        self.fixture:destroy()
    end
end

---Create a hitbox on the owner's body.
---@param owner Vessel
---@param opts HitboxConfig
---@return Hitbox
function Hitbox.new(owner, opts)
    local self = setmetatable({}, Hitbox)
    assert(owner, "Hitbox must have an owner.")
    assert(opts.damageSource, "Hitbox must have a damageSource.")
    self.owner = owner
    self.damageSource = Damage.normalizeSource(opts.damageSource) --[[@as DamageSource]]
    self.team = opts.team or owner.team
    if self.team then
        Damage.assertValidTeam(self.team)
    end
    self.ignore = opts.ignore
    self.hitOnce = opts.hitOnce == true
    self.repeatInterval = opts.repeatInterval and opts.repeatInterval > 0 and opts.repeatInterval or nil
    self.requiresLineOfSight = opts.requiresLineOfSight == true
    self.onHit = opts.onHit
    self.hitTargets = {}
    self.targetCooldowns = setmetatable({}, { __mode = "k" })

    local arc = opts.arc
    if arc then
        self.fixture = owner.collider:addArcSensor({
            dirX = arc.dirX,
            dirY = arc.dirY,
            radius = arc.radius,
            spread = arc.spread,
            backOffset = arc.backOffset,
            offsetX = opts.offsetX,
            offsetY = opts.offsetY,
            category = COLLISION_CATEGORY_HITBOX,
            mask = COLLISION_CATEGORY_HURTBOX,
            userData = self,
        })
    else
        assert(opts.radius, "Circle hitbox must have a radius.")
        self.fixture = owner.collider:addCircleSensor({
            radius = opts.radius,
            offsetX = opts.offsetX,
            offsetY = opts.offsetY,
            category = COLLISION_CATEGORY_HITBOX,
            mask = COLLISION_CATEGORY_HURTBOX,
            userData = self,
        })
    end

    return self
end

return Hitbox
