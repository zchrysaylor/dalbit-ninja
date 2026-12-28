local Vessel = require("src.vessel.Vessel")

---@class SoulDef : VesselDef
---@field speed number Movement speed in pixels/sec.
---@field direction? string Initial facing direction.
---@field hurtbox? HurtBoxConfig Optional damage receiver.
---@field hitbox? HitboxConfig Optional contact damage dealt repeatedly while overlapping (`canTakeDamage` gates repeats).
---@field health? number Initial health points. Defaults to 1.

---Shared base for moving, animated entities (Challacade's "Mob").
---Abstract: has no `new`. Concrete subclasses (`Player`, `Npc`) call `Soul.init` from their own `init`,
---override `createStateMachine`, and set `INITIAL_STATE`.
---`colliderTags` are merged with `"soul"` (and `"passThrough"` unless `"pushable"` is present).
---@class Soul : Vessel
---@field speed number Movement speed in pixels/sec.
---@field animations table Directional animation set.
---@field grid any Animation frame grid.
---@field direction? string Current facing direction.
---@field hitbox? Hitbox Optional contact damage dealt to overlapping hurtboxes.
---@field health number Current health points.
---@field previousX number Previous frame X position.
---@field previousY number Previous frame Y position.
---@field isAnimating boolean Whether animation is playing.
---@field flashTimer number Seconds left drawing the sprite solid white after a hit.
---@field surfaceTracker SurfaceTracker Per-Soul terrain surface and immersion tracker.
---@field interact? fun(self: Soul, interactor?: Vessel) Optional interaction handler.
local Soul = {}
Soul.__index = Soul
setmetatable(Soul, { __index = Vessel })

local HIT_FLASH_DURATION = 0.175

---Build animation grid and directional animations from the sprite sheet.
---@return nil
function Soul:createAnimations()
    self.grid = Anim8.newGrid(self.width, self.height, self.spriteSheet:getWidth(), self.spriteSheet:getHeight())
    self.animations.down = Anim8.newAnimation(self.grid("1-4", 1), 0.1)
    self.animations.left = Anim8.newAnimation(self.grid("1-4", 2), 0.1)
    self.animations.right = Anim8.newAnimation(self.grid("1-4", 3), 0.1)
    self.animations.up = Anim8.newAnimation(self.grid("1-4", 4), 0.1)
    self.animations.current = self.animations.down
end

---Update this Soul's persisted facing direction from a movement vector.
---@param dirX number
---@param dirY number
---@return nil
function Soul:setFacingFromVector(dirX, dirY)
    if dirX == 0 and dirY == 0 then
        return
    end

    if math.abs(dirX) > math.abs(dirY) then
        if dirX < 0 then
            self.direction = "left"
        else
            self.direction = "right"
        end
    else
        if dirY < 0 then
            self.direction = "up"
        else
            self.direction = "down"
        end
    end
end

---Record the soul's current position for post-physics movement checks.
---@return nil
function Soul:capturePreviousPosition()
    if self:isRemoved() then
        return
    end

    self.previousX = self.x
    self.previousY = self.y
end

---Set whether this Soul's active animation should play or stay paused.
---@param isAnimating boolean
---@return nil
function Soul:setIsAnimating(isAnimating)
    self.isAnimating = isAnimating
end

---Switch the active animation to match the Soul's current facing direction.
---@return nil
function Soul:syncDirectionalAnimation()
    self.direction = self.direction or "down"
    self.animations.current = self.animations[self.direction]
end

---Refresh the current directional animation and apply the active play/pause state.
---@return nil
function Soul:refreshAnimation()
    self:syncDirectionalAnimation()

    if self.isAnimating then
        self.animations.current:resume()
    else
        self.animations.current:pauseAtStart()
    end
end

---Return this Soul's movement speed scaled by its active surface profile (preserving takeoff
---water penalties while airborne so hopping cannot bypass wading speed).
---@return number
function Soul:getEffectiveSpeed()
    return self.speed * self.surfaceTracker:getSpeedScale()
end

---Return whether this Soul is currently able to receive damage.
---@return boolean
function Soul:canTakeDamage()
    return not self:isRemoved()
end

---Return whether this Soul's hitboxes may currently deal damage.
---@return boolean
function Soul:canDealDamage()
    return not self:isRemoved()
end

---Draw this Soul solid white for a duration (hit feedback).
---@param duration number Seconds to flash.
---@return nil
function Soul:flash(duration)
    self.flashTimer = math.max(self.flashTimer, duration)
end

---Advance the hit flash, then the animation and active state.
---@param dt number Delta time in seconds
---@return nil
function Soul:update(dt)
    self.flashTimer = math.max(0, self.flashTimer - dt)
    Vessel.update(self, dt)
end

---Draw this Soul, delegating the hit-flash whiteout to `Vessel:drawSprite` so immersed sprites clip cleanly.
---@return nil
function Soul:draw()
    self:drawSprite(self.flashTimer > 0)
end

---Push this Soul along the hit's travel direction, or directly away from its source point when it has none.
---Pushes straight up when the source overlaps the Soul's center exactly.
---@param hit DamageHit
---@return nil
function Soul:applyKnockback(hit)
    local dx, dy = hit.dirX, hit.dirY
    if not dx or not dy then
        local px, py = self:getPosition()
        dx, dy = px - hit.x, py - hit.y
    end
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0 then
        dx, dy = dx / len, dy / len
    else
        dx, dy = 0, -1
    end
    self:setLinearVelocity(dx * hit.knockbackSpeed, dy * hit.knockbackSpeed)
end

---Push this Soul without dealing damage or flashing (used for non-damageable hurtboxes).
---@param hit DamageHit
---@return nil
function Soul:nudge(hit)
    self:applyKnockback(hit)
end

---Apply damage and knock this Soul away from the hit source.
---Called by `Combat` when a hitbox lands on this Soul's hurtbox; subclasses can override.
---@param hit DamageHit
---@return nil
function Soul:hurt(hit)
    self:applyKnockback(hit)
    self:flash(HIT_FLASH_DURATION)

    self.health = self.health - hit.damage
    if self:isDead() then
        self:markForRemoval()
    end
end

-- TODO: implement actual player death (& animation)
---Return whether this Soul has no health remaining.
---@return boolean
function Soul:isDead()
    return self.health <= 0
end

---Assign Soul fields on top of `Vessel:init`. Fields only; `Vessel.new` builds animations and the
---state machine afterwards, and the initial state's `enterState` syncs the directional animation.
---Merges `"soul"` into `colliderTags` and adds `"passThrough"` unless `"pushable"` is present so Souls
---overlap instead of shoving. Contact hitboxes hit repeatedly while overlapping (`canTakeDamage` gates repeats).
---@param def SoulDef
---@return nil
function Soul:init(def)
    local vesselDef = Util.shallowCopy(def)
    vesselDef.tags = Tag.merge(def.tags)
    vesselDef.colliderTags = Tag.merge({ "soul" }, def.colliderTags)
    if not Tag.has(vesselDef.colliderTags, "pushable") then
        vesselDef.colliderTags = Tag.merge(vesselDef.colliderTags, { "passThrough" })
    end
    -- Characters physically occupy 14px vertically so they fit under 16px bridges and miss melee across 2-step (16px) ledges.
    vesselDef.zHeight = def.zHeight or 14
    Vessel.init(self, vesselDef)

    self.previousX = def.x
    self.previousY = def.y
    self.speed = def.speed
    self.direction = def.direction
    self.health = def.health or 1

    if not def.inert then
        if def.hurtbox then
            self.hurtbox = HurtBox.new(self, def.hurtbox)
        end
        if def.hitbox then
            self.hitbox = Hitbox.new(self, def.hitbox)
        end
    end

    self.animations = {}
    self.isAnimating = false
    self.flashTimer = 0
    self.surfaceTracker = SurfaceProfile.newTracker()
end

return Soul
