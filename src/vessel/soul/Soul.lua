local Vessel = require("src.vessel.Vessel")

---@class SoulDef : VesselDef
---@field speed number Movement speed in pixels/sec.
---@field direction? string Initial facing direction.
---@field hurtbox? HurtBoxConfig Optional damage receiver.
---@field hitbox? HitboxConfig Optional contact damage dealt to overlapping hurtboxes.
---@field health? number Initial health points.

---Shared base for moving, animated entities (Challacade's "Mob").
---Concrete subclasses (`Player`, `Npc`) register their states and enter an initial state after `Soul.new`.
---@class Soul : Vessel
---@field speed number Movement speed in pixels/sec.
---@field animations table Directional animation set.
---@field grid any Animation frame grid.
---@field direction? string Current facing direction.
---@field hurtbox? HurtBox Optional damage receiver.
---@field hitbox? Hitbox Optional contact damage dealt to overlapping hurtboxes.
---@field health number Current health points.
---@field previousX number Previous frame X position.
---@field previousY number Previous frame Y position.
---@field isAnimating boolean Whether animation is playing.
---@field interact? fun(self: Soul) Optional interaction handler.
local Soul = {}
Soul.__index = Soul
setmetatable(Soul, { __index = Vessel })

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

---Return whether this Soul is currently able to receive damage.
---@return boolean
function Soul:canTakeDamage()
    return not self:isRemoved()
end

---Push this Soul directly away from a source point.
---Pushes straight up when the source overlaps the Soul's center exactly.
---@param srcX number Source X position.
---@param srcY number Source Y position.
---@param knockbackSpeed number Knockback speed in pixels/sec.
---@return nil
function Soul:applyKnockback(srcX, srcY, knockbackSpeed)
    local px, py = self:getPosition()
    local dx, dy = px - srcX, py - srcY
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 0 then
        dx, dy = dx / len, dy / len
    else
        dx, dy = 0, -1
    end
    self:setLinearVelocity(dx * knockbackSpeed, dy * knockbackSpeed)
end

---Apply damage and knock this Soul away from the hit source.
---Called by `Combat` when a hitbox lands on this Soul's hurtbox; subclasses can override.
---@param hit DamageHit
---@return nil
function Soul:hurt(hit)
    self:applyKnockback(hit.x, hit.y, hit.knockbackSpeed)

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

---Create a new Soul. Concrete subclasses must enter their initial state after this returns.
---@generic T : Soul
---@param def SoulDef
---@param subclass? T Metatable for subclass (defaults to Soul)
---@return T
function Soul.new(def, subclass)
    local vesselDef = Util.shallowCopy(def)
    -- TODO: assert that soul is required when passing custom tag or always append soul to def
    vesselDef.tags = def.tags or { "soul" }
    local self = Vessel.new(vesselDef, subclass or Soul)

    self.previousX = def.x
    self.previousY = def.y
    self.speed = def.speed
    self.direction = def.direction
    self.health = def.health or 1

    if def.hurtbox then
        self.hurtbox = HurtBox.new(self, def.hurtbox)
    end
    -- Contact hitboxes hit repeatedly while overlapping; the target's canTakeDamage gates repeats.
    if def.hitbox then
        self.hitbox = Hitbox.new(self, def.hitbox)
    end

    self.animations = {}
    self.isAnimating = false
    self:createAnimations()
    self:syncDirectionalAnimation()

    self:createStateMachine()

    return self
end

return Soul
