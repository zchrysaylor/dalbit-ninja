local Husk = require("src.vessel.husk.Husk")
local Vessel = require("src.vessel.Vessel")

---@class ProjectileDef : HuskDef
---@field name string Stable registry/inventory name for this projectile.
---@field owner? Vessel Entity that fired the projectile; never damaged by it. Supplies the default team.
---@field dirX number Launch direction X component.
---@field dirY number Launch direction Y component.
---@field speed number Launch speed in pixels per second.
---@field lifetime? number Lifetime in seconds before self-destruction.
---@field rotationSpeed? number Draw rotation speed in radians per second.
---@field damageSource DamageSourceConfig Damage dealt on hit.
---@field hitRadius? number Hitbox radius around the projectile center.
---@field hitboxOffsetY? number Vertical hitbox offset in pixels (defaults to `DEFAULT_HITBOX_OFFSET_Y`).
---@field hitStaticBodies? boolean Whether static bodies such as walls stop the projectile.
---@field destroyOnHit? boolean Whether this projectile destroys itself after a hit.
---@field launchWorldZ? number Initial absolute launch height in pixels (defaults to `elevation + z`).
---@field dropCoeff? number Parabolic downhill drop coefficient (`0` for flat flight).
---@field dropStartDist? number Horizontal travel distance before downhill descent begins (clears launch rim).

---@class Projectile : Husk
---@field name string Stable registry/inventory name for this projectile.
---@field owner? Vessel Entity that fired the projectile.
---@field speed number Launch speed in pixels per second.
---@field lifetime number Lifetime in seconds before self-destruction.
---@field rotationSpeed number Draw rotation speed in radians per second.
---@field hitbox Hitbox Damage-dealing sensor around the projectile center.
---@field hitRadius number Radius used for hitbox and wall detection around the projectile center.
---@field hitStaticBodies boolean Whether static bodies such as walls stop the projectile.
---@field destroyOnHit boolean Whether this projectile destroys itself after a hit.
---@field launchWorldZ number Initial absolute launch height in pixels.
---@field dropCoeff number Parabolic downhill drop coefficient (`0` for flat flight; assumes straight travel along `travelDist`).
---@field dropStartDist number Horizontal travel distance before downhill descent begins.
---@field travelDist number Accumulated ground-plane travel distance since spawn.
---@field prevX number Previous ground-plane X used to accumulate `travelDist`.
---@field prevY number Previous ground-plane Y used to accumulate `travelDist`.
---@field hitGround boolean True once a descending projectile touches the surface below (removed after `Combat:resolve()` so steep close-range hits still register).
---@field supportPlatform? PlatformRecord Platform deck currently beneath this projectile, if any.
local Projectile = {}
Projectile.__index = Projectile
setmetatable(Projectile, { __index = Husk })

-- Aligns chest-height projectile hitboxes with foot-centered character hurtboxes without depending on `Player`.
local DEFAULT_HITBOX_OFFSET_Y = -3

---Return whether the collider is world geometry that should stop this projectile at its current flight height.
---Static vessels that carry an active damageable `HurtBox` are left to `Combat` so sensor resolution is not
---preempted by `checkStaticHits`.
---@param collider collider
---@return boolean
function Projectile:isStaticHitCollider(collider)
    local owner = collider.owner
    if owner and owner ~= self.owner and owner.hurtbox and owner.canTakeDamage and owner:canTakeDamage() then
        return false
    end
    return Height.staticColliderBlocksAtZ(collider, Height.getWorldZ(self), self)
end

---Stop at the first wall or other static body in the projectile's hit radius.
---Damage is not dealt here; the projectile's hitbox is resolved by `Combat`.
---@return nil
function Projectile:checkStaticHits()
    if self:isRemoved() or not self.hitStaticBodies then
        return
    end

    local world = self.collider.body:getWorld()
    local hits = Collision.queryCircleArea(world, self.x, self.y, self.hitRadius, function(collider)
        return self:isStaticHitCollider(collider)
    end, 1)

    if #hits > 0 then
        self:markForRemoval()
    end
end

---Advance projectile animation, lifetime, and spin rotation.
---@param dt number Delta time in seconds.
---@return nil
function Projectile:update(dt)
    if self:isRemoved() then
        return
    end

    Husk.update(self, dt)

    self.lifetime = self.lifetime - dt
    if self.lifetime <= 0 then
        self:markForRemoval()
        return
    end

    self.rotation = self.rotation + self.rotationSpeed * dt
end

---Check ground impact and wall hits after physics has stepped, positions are synced, and Combat has resolved hits.
---@param dt number Delta time in seconds
---@return nil
function Projectile:postPhysicsUpdate(dt)
    if self:isRemoved() then
        return
    end

    Husk.postPhysicsUpdate(self, dt)
    if self.hitGround then
        self:markForRemoval()
        return
    end
    self:checkStaticHits()
end

---Assign Projectile fields on top of `Husk:init` and launch the body.
---@param def ProjectileDef
---@return nil
function Projectile:init(def)
    local projectileDef = Util.shallowCopy(def)
    projectileDef.bodyType = "dynamic"
    -- Projectiles never push bodies: damage comes from the hitbox and walls stop them via
    -- checkStaticHits, so a solid body would only bounce shurikens off targets before they land.
    projectileDef.sensor = true
    projectileDef.colliderTags = def.colliderTags or { "projectile" }
    projectileDef.team = def.team or (def.owner and def.owner.team)

    Husk.init(self, projectileDef)

    self.name = def.name
    self.owner = def.owner
    self.speed = def.speed
    self.lifetime = def.lifetime or 1
    self.rotationSpeed = def.rotationSpeed or 0
    self.hitRadius = def.hitRadius or math.max(def.width, def.height) / 2
    self.hitStaticBodies = def.hitStaticBodies ~= false
    self.destroyOnHit = def.destroyOnHit ~= false
    self.launchWorldZ = def.launchWorldZ or Height.getWorldZ(self)
    self.dropCoeff = def.dropCoeff or 0
    self.dropStartDist = def.dropStartDist or 0
    self.travelDist = 0
    self.prevX = self.x
    self.prevY = self.y
    self.hitGround = false
    self.hitbox = Hitbox.new(self, {
        radius = self.hitRadius,
        offsetY = def.hitboxOffsetY or DEFAULT_HITBOX_OFFSET_Y,
        damageSource = def.damageSource,
        ignore = def.owner,
        hitOnce = true,
        onHit = function()
            if self.destroyOnHit then
                self:markForRemoval()
            end
        end,
    })

    self:setLinearVelocity(def.dirX * self.speed, def.dirY * self.speed)
end

---Create a new projectile. Inherits `INITIAL_STATE` from `Husk`.
---@param def ProjectileDef
---@return Projectile
function Projectile.new(def)
    return Vessel.new(def, Projectile)
end

return Projectile
