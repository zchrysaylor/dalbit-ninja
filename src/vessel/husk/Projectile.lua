local Husk = require("src.vessel.husk.Husk")
local Vessel = require("src.vessel.Vessel")

---@class ProjectileDef : HuskDef
---@field name string Stable registry/inventory name for this projectile.
---@field owner? Vessel Entity that fired the projectile; never damaged by it. Supplies the default team.
---@field dirX number Normalized launch direction X component.
---@field dirY number Normalized launch direction Y component.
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

---Sensor-backed flying Husk that sweeps for cover and ground impacts in `advance()`.
---Carries a `hitOnce` damage hitbox and waits one step after stopping so Box2D overlaps
---at the impact point still resolve in `Combat`.
---@class Projectile : Husk
---@field name string Stable registry/inventory name for this projectile.
---@field owner? Vessel Entity that fired the projectile.
---@field dirX number Normalized launch direction X component.
---@field dirY number Normalized launch direction Y component.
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
---@field hitGround boolean True once a descending projectile touches the surface below.
---@field stopped boolean True once `advance` hits cover or ground.
---@field impactResolved boolean True on the step after stopping, when overlaps at the impact point are known.
local Projectile = {}
Projectile.__index = Projectile
setmetatable(Projectile, { __index = Husk })

-- Aligns chest-height projectile hitboxes with foot-centered character hurtboxes without depending on `Player`.
local DEFAULT_HITBOX_OFFSET_Y = -3
-- Spacing between cover checks along each step's path; finer than any cover, so results match at every frame rate.
local SWEEP_STEP_PX = 1

---Return whether the collider is world geometry that should stop this projectile at its current flight height.
---Static vessels that carry an active damageable `HurtBox` are left to `Combat` so sensor resolution is not
---preempted by `advance`.
---@param collider collider
---@return boolean
function Projectile:isStaticHitCollider(collider)
    local owner = collider.owner
    if owner and owner ~= self.owner and owner.hurtbox and owner.canTakeDamage and owner:canTakeDamage() then
        return false
    end
    return Height.staticColliderBlocksAtZ(collider, Height.getWorldZ(self), self)
end

---Return whether a wall or other static body lies within the projectile's hit radius.
---@return boolean
function Projectile:touchesCover()
    if not self.hitStaticBodies then
        return false
    end

    local world = self.collider.body:getWorld()
    local hits = Collision.queryCircleArea(world, self.x, self.y, self.hitRadius, function(collider)
        return self:isStaticHitCollider(collider)
    end, 1)
    return #hits > 0
end

---Return whether any solid static fixture's bounds meet the hit circle's sweep from start to end.
---Ignores height, which changes along a descending step; `touchesCover` does the exact check.
---@param startX number
---@param startY number
---@param endX number
---@param endY number
---@return boolean
function Projectile:mayTouchCover(startX, startY, endX, endY)
    if not self.hitStaticBodies then
        return false
    end

    local r = self.hitRadius
    local found = false
    self.collider.body:getWorld():queryBoundingBox(
        math.min(startX, endX) - r,
        math.min(startY, endY) - r,
        math.max(startX, endX) + r,
        math.max(startY, endY) + r,
        function(fixture)
            found = not fixture:isSensor() and fixture:getBody():getType() == "static"
            return not found
        end
    )
    return found
end

---Sync to the stepped physics body by sweeping the path flown this step, updating flight height along the way.
---Stops at the first cover or ground impact and rests the body there for one more step: Box2D reports sensor
---overlaps a step late, so targets touched at the impact point only reach `Combat` on the next step.
---Replaces `syncPosition` for projectiles; call after the physics step and before `Combat:resolve()`.
---@param mapQuery? MapQuery
---@return nil
function Projectile:advance(mapQuery)
    if self:isRemoved() then
        return
    end
    if self.stopped then
        self.impactResolved = true
        return
    end

    -- `x, y` still hold the start of this step: nothing else syncs a projectile to its body.
    local startX, startY = self.x, self.y
    local endX, endY = self.collider:getPosition()
    local dx, dy = endX - startX, endY - startY
    local nearCover = self:mayTouchCover(startX, startY, endX, endY)
    -- Flat flight in the open has nothing to hit along the way, so it only needs the end of the step.
    local steps = 1
    if nearCover or self.dropCoeff > 0 then
        steps = math.max(1, math.ceil(math.sqrt(dx * dx + dy * dy) / SWEEP_STEP_PX))
    end
    for i = 1, steps do
        self.x = startX + dx * i / steps
        self.y = startY + dy * i / steps
        ProjectileFlight.updateSurface(self, mapQuery)
        if self.hitGround or (nearCover and self:touchesCover()) then
            self.stopped = true
            self.collider:setPosition(self.x, self.y)
            self:setLinearVelocity(0, 0)
            return
        end
    end
end

---Return the travel direction hits push along, independent of where the step left the projectile.
---@return number dirX
---@return number dirY
function Projectile:getHitDirection()
    return self.dirX, self.dirY
end

---Return the projectile's flight height for `Combat` line-of-sight checks so cover blocks hits at flight height.
---@return number
function Projectile:getSightZ()
    return Height.getWorldZ(self)
end

---Advance projectile animation, lifetime, and spin rotation.
---@param dt number Delta time in seconds.
---@return nil
function Projectile:update(dt)
    if self:isRemoved() or self.stopped then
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

---Remove the projectile once Combat has resolved hits at its cover or ground impact point.
---@param dt number Delta time in seconds
---@return nil
function Projectile:postPhysicsUpdate(dt)
    if self:isRemoved() then
        return
    end

    Husk.postPhysicsUpdate(self, dt)
    if self.impactResolved then
        self:markForRemoval()
    end
end

---Assign Projectile fields on top of `Husk:init` and launch the body.
---@param def ProjectileDef
---@return nil
function Projectile:init(def)
    local projectileDef = Util.shallowCopy(def)
    projectileDef.bodyType = "dynamic"
    -- Projectiles never push bodies: damage comes from the hitbox and walls stop them via
    -- advance, so a solid body would only bounce shurikens off targets before they land.
    projectileDef.sensor = true
    projectileDef.colliderTags = def.colliderTags or { "projectile" }
    projectileDef.team = def.team or (def.owner and def.owner.team)

    Husk.init(self, projectileDef)

    self.name = def.name
    self.owner = def.owner
    self.dirX = def.dirX
    self.dirY = def.dirY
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
    self.stopped = false
    self.impactResolved = false
    self.hitbox = Hitbox.new(self, {
        radius = self.hitRadius,
        offsetY = def.hitboxOffsetY or DEFAULT_HITBOX_OFFSET_Y,
        damageSource = def.damageSource,
        ignore = def.owner,
        hitOnce = true,
        requiresLineOfSight = true,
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
