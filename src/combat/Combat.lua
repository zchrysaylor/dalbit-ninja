---@class DamageHit
---@field source Vessel Vessel carrying the hitbox that dealt the damage.
---@field hitbox Hitbox Hitbox that landed.
---@field damage number Damage amount.
---@field knockbackSpeed number Knockback speed applied by the damage source.
---@field stunDuration number Seconds the target's AI is suspended so knockback plays out.
---@field hitstopDuration number Seconds the realm freezes for this hit.
---@field x number Source X position.
---@field y number Source Y position.
---@field damageType string Source damage type.
---@field team? string Source team.

---@class CombatOverlap
---@field hitbox Hitbox
---@field hurtbox HurtBox

---Per-world hit resolver. Records hitbox/hurtbox sensor overlaps from Box2D contact callbacks
---during the physics step, then applies damage in `resolve()` after the step, because the world
---must not be modified from inside a callback.
---@class Combat
---@field world love.World
---@field overlaps CombatOverlap[] Currently touching pairs, in contact-begin order.
local Combat = {}
Combat.__index = Combat

---Return the (hitbox, hurtbox) pair for two fixtures, or nil when they are not one of each.
---@param fixtureA love.Fixture
---@param fixtureB love.Fixture
---@return Hitbox?
---@return HurtBox?
local function classify(fixtureA, fixtureB)
    local a = fixtureA:getUserData()
    local b = fixtureB:getUserData()
    if getmetatable(a) == Hitbox and getmetatable(b) == HurtBox then
        return a, b
    end
    if getmetatable(b) == Hitbox and getmetatable(a) == HurtBox then
        return b, a
    end
    return nil, nil
end

---Record a new hitbox/hurtbox overlap.
---@param fixtureA love.Fixture
---@param fixtureB love.Fixture
---@return nil
function Combat:beginContact(fixtureA, fixtureB)
    local hitbox, hurtbox = classify(fixtureA, fixtureB)
    if not hitbox then
        return
    end

    table.insert(self.overlaps, { hitbox = hitbox, hurtbox = hurtbox })
end

---Forget an ended hitbox/hurtbox overlap.
---Also fires outside the physics step when a body is deactivated/destroyed or a fixture is destroyed.
---@param fixtureA love.Fixture
---@param fixtureB love.Fixture
---@return nil
function Combat:endContact(fixtureA, fixtureB)
    local hitbox, hurtbox = classify(fixtureA, fixtureB)
    if not hitbox then
        return
    end

    for i = #self.overlaps, 1, -1 do
        local overlap = self.overlaps[i]
        if overlap.hitbox == hitbox and overlap.hurtbox == hurtbox then
            table.remove(self.overlaps, i)
            return
        end
    end
end

---Return whether no static, solid geometry blocks a line between two bodies at `sightZ`.
---Block colliders only obstruct sight when their `[base, top)` interval contains `sightZ`;
---non-block static walls always obstruct sight.
---@param fromBody love.Body
---@param toBody love.Body
---@param sightZ? number Height in pixels of the sight ray (defaults to `nil`, where all static fixtures block).
---@return boolean
function Combat:hasLineOfSight(fromBody, toBody, sightZ)
    local fromX, fromY = fromBody:getPosition()
    local toX, toY = toBody:getPosition()
    if fromX == toX and fromY == toY then
        return true
    end

    local blocked = false
    self.world:rayCast(fromX, fromY, toX, toY, function(fixture)
        local body = fixture:getBody()
        if body ~= fromBody and body ~= toBody and body:getType() == "static" and not fixture:isSensor() then
            local meta = body:getUserData()
            if sightZ ~= nil and type(meta) == "table" and meta.kind == "block" then
                if meta.base <= sightZ and sightZ < meta.top then
                    blocked = true
                    return 0
                end
                return -1
            end
            blocked = true
            return 0
        end
        return -1
    end)

    return not blocked
end

---Return whether a hitbox may damage a hurtbox right now.
---@param hitbox Hitbox
---@param hurtbox HurtBox
---@return boolean
function Combat:canHit(hitbox, hurtbox)
    local attacker = hitbox.owner
    local target = hurtbox.owner

    if not hitbox:isActive() or attacker:isRemoved() or target:isRemoved() then
        return false
    end

    if target == attacker or target == hitbox.ignore then
        return false
    end

    if hurtbox.damageable then
        if not target.hurt then
            return false
        end
    elseif not target.nudge or not hitbox.hitOnce then
        -- Only discrete attacks (`hitOnce`) nudge non-damageable targets; passive contact hitboxes
        -- would otherwise shove peaceful NPCs every frame they overlap.
        return false
    end

    -- e.g. a stunned Npc's contact hitbox stays harmless while it is knocked back
    if attacker.canDealDamage and not attacker:canDealDamage() then
        return false
    end

    if hitbox.team and hitbox.team == hurtbox:getTeam() then
        return false
    end

    if not hurtbox:acceptsType(hitbox.damageSource.type) then
        return false
    end

    if target.canTakeDamage and not target:canTakeDamage() then
        return false
    end

    if not hitbox:canHitAgain(target) then
        return false
    end

    if not Height.vesselsOverlapZ(attacker, target) then
        return false
    end

    if hitbox.requiresLineOfSight then
        local sightZ = math.min(Height.getWorldZ(attacker), Height.getWorldZ(target)) + 6
        if not self:hasLineOfSight(attacker.collider.body, target.collider.body, sightZ) then
            return false
        end
    end

    return true
end

---Apply a landed hit to the hurtbox's owner and notify the hitbox.
---Damageable hurtboxes call `target:hurt(hit)` and announce `Events.REALM_HIT_LANDED` (hitstop,
---camera shake); non-damageable hurtboxes call `target:nudge(hit)` with no damage or hit effects.
---@param hitbox Hitbox
---@param hurtbox HurtBox
---@return nil
function Combat:applyHit(hitbox, hurtbox)
    local attacker = hitbox.owner
    local target = hurtbox.owner
    local x, y = attacker:getPosition()
    local isDamageable = hurtbox.damageable

    ---@type DamageHit
    local hit = {
        source = attacker,
        hitbox = hitbox,
        damage = isDamageable and hitbox.damageSource.amount or 0,
        knockbackSpeed = hitbox.damageSource.knockbackSpeed * hurtbox.knockbackScale,
        stunDuration = hitbox.damageSource.stunDuration,
        hitstopDuration = isDamageable and hitbox.damageSource.hitstopDuration or 0,
        x = x,
        y = y,
        damageType = hitbox.damageSource.type,
        team = hitbox.team,
    }

    if isDamageable then
        target:hurt(hit)
        hitbox:recordHit(target)
        Herald.decree(Events.REALM_HIT_LANDED, hit)
        return
    end

    target:nudge(hit)
    hitbox:recordHit(target)
end

---Resolve every current overlap. Call once per frame after the physics step and position sync.
---@return nil
function Combat:resolve()
    -- Iterate a snapshot: hurt/onHit can deactivate bodies or destroy fixtures, which fires
    -- endContact and removes entries from self.overlaps mid-loop.
    local overlaps = Util.shallowCopy(self.overlaps)
    for _, overlap in ipairs(overlaps) do
        if self:canHit(overlap.hitbox, overlap.hurtbox) then
            self:applyHit(overlap.hitbox, overlap.hurtbox)
        end
    end
end

---Create a resolver and register it as the world's contact listener.
---Box2D allows one listener per world, so this owns the world's callbacks.
---@param world love.World
---@return Combat
function Combat.new(world)
    local self = setmetatable({}, Combat)
    self.world = world
    self.overlaps = {}

    world:setCallbacks(function(fixtureA, fixtureB)
        self:beginContact(fixtureA, fixtureB)
    end, function(fixtureA, fixtureB)
        self:endContact(fixtureA, fixtureB)
    end, function(fixtureA, fixtureB, contact)
        Height.preSolve(fixtureA, fixtureB, contact)
    end)

    return self
end

return Combat
