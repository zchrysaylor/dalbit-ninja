--- Factory and instance methods for Box2D colliders. Owns the Box2D world, its contact callbacks,
--- tag-based ignore rules, and the per-step collision tracker.
local shapes = require("src.engine.shapes")
local physicsIgnore = require("src.engine.physicsIgnore")

local COLLIDE_WITH_ALL_CATEGORIES = 0xFFFF
-- Seconds a temporary pair-ignore lasts when no duration is given.
local DEFAULT_TEMPORARY_IGNORE_DURATION = 0.25

---Receiver for forwarded Box2D begin/end contact callbacks (e.g. `Combat`).
---@class ContactListener
---@field beginContact fun(self: ContactListener, fixtureA: love.Fixture, fixtureB: love.Fixture)
---@field endContact fun(self: ContactListener, fixtureA: love.Fixture, fixtureB: love.Fixture)

---@class TemporaryIgnore
---@field a collider
---@field b collider
---@field remaining number Seconds left before the pair collides again.

---@class HeldIgnore
---@field a collider
---@field b collider

---@class physics
---@field world love.World
---@field ignoreRules table<ColliderTag, table<ColliderTag, true>> Symmetric tag-pair ignore rules.
---@field temporaryIgnores TemporaryIgnore[] Timed collider-pair ignores.
---@field heldIgnores table<HeldIgnore, true> Collider-pair ignores held until released.
---@field deferredActions fun()[] Actions queued during the step, run after `world:update`.
---@field collisions CollisionTracker Touching/blocking contacts from the latest step.
---@field contactListener ContactListener? Receives forwarded begin/end contact callbacks.
local physics = {}
physics.__index = physics

---Canonical set of valid Box2D collider tags and default ignore queries (re-exported from `physicsIgnore`).
physics.COLLIDER_TAGS = physicsIgnore.COLLIDER_TAGS
physics.isColliderTag = physicsIgnore.isColliderTag
physics.assertColliderTag = physicsIgnore.assertColliderTag
physics.assertMetadataTag = physicsIgnore.assertMetadataTag
physics.defaultIgnores = physicsIgnore.defaultIgnores
physics.tagsIgnore = physicsIgnore.tagsIgnore
physics.colliderIgnores = physicsIgnore.colliderIgnores

---Thin wrapper around a Box2D body/shape/fixture triple with a tag system.
---@class collider
---@field body love.Body
---@field shape love.Shape
---@field fixture love.Fixture
---@field owner table The object that owns this collider
---@field physics physics Physics instance that created this collider
---@field tags table<ColliderTag, boolean>
---@field block? any Height metadata attached to `"block"` colliders.
---@field savedTags? table<ColliderTag, boolean> Tags stashed by `ignore()`, restored by `unignore()`.
---@field savedFilters? table<love.Fixture, integer[]> Fixture filter data stashed by `ignore()`.
local collider = {}
collider.__index = collider

---Set the world position of the collider's body.
---@param x number
---@param y number
---@return nil
function collider:setPosition(x, y)
    self.body:setPosition(x, y)
end

---Get the world position of the collider's body.
---@return number x
---@return number y
function collider:getPosition()
    return self.body:getPosition()
end

---Set the linear velocity of the collider's body.
---@param vx number Horizontal velocity in pixels/sec
---@param vy number Vertical velocity in pixels/sec
---@return nil
function collider:setLinearVelocity(vx, vy)
    self.body:setLinearVelocity(vx, vy)
end

---Get the linear velocity of the collider's body.
---@return number vx
---@return number vy
function collider:getLinearVelocity()
    return self.body:getLinearVelocity()
end

---Set the linear damping (drag) on the collider's body.
---@param ld number Damping coefficient (0 = no drag)
---@return nil
function collider:setLinearDamping(ld)
    self.body:setLinearDamping(ld)
end

---Get the linear damping of the collider's body.
---@return number ld
function collider:getLinearDamping()
    return self.body:getLinearDamping()
end

---Attach arbitrary data to the collider's body (e.g. warp metadata).
---@param data any
---@return nil
function collider:setUserData(data)
    self.body:setUserData(data)
end

---Retrieve data previously attached with setUserData.
---@return any
function collider:getUserData()
    return self.body:getUserData()
end

---Destroy the underlying Box2D body, removing it from the world.
---@return nil
function collider:destroy()
    self.body:destroy()
end

---Return true if this collider's body has been destroyed.
---@return boolean
function collider:isDestroyed()
    return self.body:isDestroyed()
end

---Add one or more collider tags to this collider.
---@param ... ColliderTag Tag names
---@return nil
function collider:addTags(...)
    for _, tag in ipairs({ ... }) do
        if tag then
            physicsIgnore.assertColliderTag(tag)
            self.tags[tag] = true
        end
    end
end

---Remove one or more collider tags from this collider.
---@param ... ColliderTag Tag names
---@return nil
function collider:removeTags(...)
    for _, tag in ipairs({ ... }) do
        if tag then
            physicsIgnore.assertColliderTag(tag)
            self.tags[tag] = nil
        end
    end
end

---Remove all tags from this collider.
---@return nil
function collider:removeAllTags()
    self.tags = {}
end

---Return true if this collider has the given collider tag.
---@param tag ColliderTag
---@return boolean
function collider:hasTag(tag)
    physicsIgnore.assertColliderTag(tag)
    return self.tags[tag] == true
end

---Stop this collider from colliding with anything until `unignore()`: swaps its tags for `"ignore"`
---and clears the collision mask on its non-sensor fixtures (sensors keep their hitbox/hurtbox filters).
---@return nil
function collider:ignore()
    if self.savedTags then
        return
    end
    self.savedTags = self.tags
    self.savedFilters = {}
    self.tags = { ignore = true }
    for _, fixture in ipairs(self.body:getFixtures()) do
        if not fixture:isSensor() then
            self.savedFilters[fixture] = { fixture:getFilterData() }
            fixture:setFilterData(COLLISION_CATEGORY_DEFAULT, 0, 0)
        end
    end
end

---Restore the tags and fixture filters saved by `ignore()`. No-op when not ignored.
---@return nil
function collider:unignore()
    if not self.savedTags then
        return
    end
    self.tags = self.savedTags
    for fixture, filter in pairs(self.savedFilters) do
        if not fixture:isDestroyed() then
            fixture:setFilterData(filter[1], filter[2], filter[3])
        end
    end
    self.savedTags = nil
    self.savedFilters = nil
end

---Return colliders touching this one after the latest step, optionally filtered by tag(s).
---@param tagOrTags? ColliderTag|ColliderTag[]
---@return collider[]
function collider:getCollisions(tagOrTags)
    return self.physics.collisions:get(self, tagOrTags)
end

---Return colliders pushing back on this one along `(dirX, dirY)`, optionally filtered by tag(s).
---@param tagOrTags? ColliderTag|ColliderTag[]
---@param dirX number
---@param dirY number
---@return collider[]
function collider:getBlockingCollisions(tagOrTags, dirX, dirY)
    return self.physics.collisions:getBlocking(self, tagOrTags, dirX, dirY)
end

---Return true when this collider touches any collider, optionally filtered by tag(s).
---@param tagOrTags? ColliderTag|ColliderTag[]
---@return boolean
function collider:isTouching(tagOrTags)
    return self.physics.collisions:isTouching(self, tagOrTags)
end

---@class SensorFilterOpts
---@field category integer Fixture category bits.
---@field mask integer Categories this sensor overlaps.
---@field userData any Data stored on the fixture (e.g. the owning Hitbox).

---Attach a massless sensor fixture with the given shape to this collider's body.
---Sensors report overlaps through world contact callbacks but never push bodies apart.
---Their filter group is 0 so any negative body filter group does not suppress sensor contacts.
---@param shape love.Shape Shape in body-local coordinates.
---@param opts SensorFilterOpts
---@return love.Fixture
function collider:addSensor(shape, opts)
    -- Zero density keeps the body's mass (and so knockback/chase forces) unchanged.
    local fixture = love.physics.newFixture(self.body, shape, 0)
    fixture:setSensor(true)
    fixture:setFilterData(opts.category, opts.mask, 0)
    fixture:setUserData(opts.userData)
    return fixture
end

---@class CircleSensorOpts : SensorFilterOpts
---@field radius number Circle sensor radius in pixels.
---@field offsetX? number Horizontal offset from body center.
---@field offsetY? number Vertical offset from body center.

---Attach a massless circle sensor fixture to this collider's body.
---@param opts CircleSensorOpts
---@return love.Fixture
function collider:addCircleSensor(opts)
    local shape = love.physics.newCircleShape(opts.offsetX or 0, opts.offsetY or 0, opts.radius)
    return self:addSensor(shape, opts)
end

---@class ArcSensorOpts : SensorFilterOpts
---@field dirX number Opening direction X component (normalized).
---@field dirY number Opening direction Y component (normalized).
---@field radius number Reach from the arc origin to the arc edge.
---@field spread number Angle covered by the arc in radians.
---@field backOffset? number Distance the apex sits behind the arc origin.
---@field offsetX? number Horizontal offset from body center.
---@field offsetY? number Vertical offset from body center.

---Attach a massless slash-arc sensor fixture to this collider's body (see `shapes.arc`).
---@param opts ArcSensorOpts
---@return love.Fixture
function collider:addArcSensor(opts)
    local shape =
        shapes.arc(opts.dirX, opts.dirY, opts.radius, opts.spread, opts.backOffset, opts.offsetX, opts.offsetY)
    return self:addSensor(shape, opts)
end

---@class BoxFixtureOpts
---@field offsetX? number Horizontal offset from body center in pixels. Defaults to 0.
---@field offsetY? number Vertical offset from body center in pixels. Defaults to 0.
---@field width number Rectangle width in pixels.
---@field height number Rectangle height in pixels.
---@field density? number Fixture density. Defaults to 1.
---@field group? number Collision filter group.
---@field sensor? boolean Whether this fixture is a sensor.

---Attach an additional solid rectangle fixture to this collider's body in body-local coordinates.
---@param opts BoxFixtureOpts
---@return love.Fixture
function collider:addBox(opts)
    local shape = love.physics.newRectangleShape(opts.offsetX or 0, opts.offsetY or 0, opts.width, opts.height)
    local fixture = love.physics.newFixture(self.body, shape, opts.density or 1)
    if opts.group ~= nil then
        fixture:setFilterData(COLLISION_CATEGORY_DEFAULT, COLLIDE_WITH_ALL_CATEGORIES, opts.group)
    end
    if opts.sensor then
        fixture:setSensor(true)
    end
    fixture:setUserData(self)
    return fixture
end

---@class ColliderOpts
---@field width? number Collider width in pixels.
---@field height? number Collider height in pixels.
---@field bevel? number Octagon corner bevel in pixels.
---@field bodyType? love.BodyType Box2D body type. Defaults to "dynamic".
---@field shape? "rectangle"|"octagon" Collider shape. Defaults to "rectangle".
---@field density? number Fixture density. Defaults to 1.
---@field restitution? number Fixture bounciness.
---@field group? number Collision filter group.
---@field sensor? boolean Whether the primary fixture is a sensor.
---@field tags? ColliderTag[] Initial collider tags.

---Create a new collider in the physics world.
---Registers the returned collider as the primary fixture's user data so spatial queries can recover it.
---@param x number Center X position in pixels
---@param y number Center Y position in pixels
---@param opts? ColliderOpts
---@return collider
function physics:collider(x, y, opts)
    opts = opts or {}
    local width = opts.width or 16
    local height = opts.height or 16
    local bevel = opts.bevel or 4
    local bodyType = opts.bodyType or "dynamic"
    local shape = opts.shape or "rectangle"
    local density = opts.density or 1

    local body = love.physics.newBody(self.world, x, y, bodyType)
    body:setFixedRotation(true)

    local physicsShape
    if shape == "octagon" then
        physicsShape = shapes.octagon(width, height, bevel)
    else
        physicsShape = shapes.rectangle(width, height)
    end

    local fixture = love.physics.newFixture(body, physicsShape, density)
    if opts.restitution then
        fixture:setRestitution(opts.restitution)
    end
    if opts.group ~= nil then
        fixture:setFilterData(COLLISION_CATEGORY_DEFAULT, COLLIDE_WITH_ALL_CATEGORIES, opts.group)
    end
    if opts.sensor then
        fixture:setSensor(true)
    end

    local physicsCollider = setmetatable({
        body = body,
        shape = physicsShape,
        fixture = fixture,
        physics = self,
        tags = {},
    }, collider)
    if opts.tags then
        for i = 1, #opts.tags do
            local tag = opts.tags[i]
            physicsIgnore.assertColliderTag(tag)
            physicsCollider.tags[tag] = true
        end
    end

    fixture:setUserData(physicsCollider)

    return physicsCollider
end

---Set the receiver for forwarded begin/end contact callbacks (Box2D allows one listener per world).
---@param listener ContactListener?
---@return nil
function physics:setContactListener(listener)
    self.contactListener = listener
end

---Stop colliders tagged `tagA` from colliding with colliders tagged `tagB` (symmetric).
---@param tagA ColliderTag
---@param tagB ColliderTag
---@return nil
function physics:addIgnoreRule(tagA, tagB)
    physicsIgnore.assertColliderTag(tagA)
    physicsIgnore.assertColliderTag(tagB)
    self.ignoreRules[tagA] = self.ignoreRules[tagA] or {}
    self.ignoreRules[tagB] = self.ignoreRules[tagB] or {}
    self.ignoreRules[tagA][tagB] = true
    self.ignoreRules[tagB][tagA] = true
end

---Remove a symmetric tag-pair ignore rule.
---@param tagA ColliderTag
---@param tagB ColliderTag
---@return nil
function physics:removeIgnoreRule(tagA, tagB)
    physicsIgnore.assertColliderTag(tagA)
    physicsIgnore.assertColliderTag(tagB)
    if self.ignoreRules[tagA] then
        self.ignoreRules[tagA][tagB] = nil
    end
    if self.ignoreRules[tagB] then
        self.ignoreRules[tagB][tagA] = nil
    end
end

---Remove every tag-pair ignore rule, defaults included.
---@return nil
function physics:clearIgnoreRules()
    self.ignoreRules = {}
end

---Return the index of the temporary ignore for the unordered pair `(colA, colB)`, or nil.
---@param ignores TemporaryIgnore[]
---@param colA collider
---@param colB collider
---@return integer?
local function findTemporaryIgnore(ignores, colA, colB)
    for i = 1, #ignores do
        local entry = ignores[i]
        if (entry.a == colA and entry.b == colB) or (entry.a == colB and entry.b == colA) then
            return i
        end
    end
    return nil
end

---Stop `colA` and `colB` from colliding for `duration` seconds (refreshes an existing pair).
---@param colA collider
---@param colB collider
---@param duration? number Seconds; defaults to 0.25.
---@return nil
function physics:addTemporaryIgnore(colA, colB, duration)
    duration = duration or DEFAULT_TEMPORARY_IGNORE_DURATION
    local index = findTemporaryIgnore(self.temporaryIgnores, colA, colB)
    if index then
        local entry = self.temporaryIgnores[index]
        entry.remaining = math.max(entry.remaining, duration)
        return
    end
    table.insert(self.temporaryIgnores, { a = colA, b = colB, remaining = duration })
end

---Return whether `colA` and `colB` currently ignore each other through a temporary ignore.
---@param colA collider
---@param colB collider
---@return boolean
function physics:isPairIgnored(colA, colB)
    return findTemporaryIgnore(self.temporaryIgnores, colA, colB) ~= nil
end

---Drop every temporary pair-ignore (e.g. on map teardown).
---@return nil
function physics:clearTemporaryIgnores()
    self.temporaryIgnores = {}
end

---Stop `colA` and `colB` from colliding until the returned handle is released.
---@param colA collider
---@param colB collider
---@return HeldIgnore handle
function physics:holdCollisionIgnore(colA, colB)
    local handle = { a = colA, b = colB }
    self.heldIgnores[handle] = true
    return handle
end

---Release a held pair-ignore. Returns false when the handle was not held.
---@param handle HeldIgnore
---@return boolean released
function physics:releaseCollisionIgnore(handle)
    if not self.heldIgnores[handle] then
        return false
    end
    self.heldIgnores[handle] = nil
    return true
end

---Return whether contact between `colA` and `colB` should be disabled by a pair ignore or tag rule.
---@param colA collider
---@param colB collider
---@return boolean
function physics:shouldIgnoreCollision(colA, colB)
    if self:isPairIgnored(colA, colB) then
        return true
    end
    for handle in pairs(self.heldIgnores) do
        if (handle.a == colA and handle.b == colB) or (handle.a == colB and handle.b == colA) then
            return true
        end
    end
    for tagA in pairs(colA.tags) do
        local rules = self.ignoreRules[tagA]
        if rules then
            for tagB in pairs(colB.tags) do
                if rules[tagB] then
                    return true
                end
            end
        end
    end
    return false
end

---Queue `fn` to run after the current physics step (the world is locked inside callbacks).
---@param fn fun()
---@return nil
function physics:defer(fn)
    table.insert(self.deferredActions, fn)
end

---Step the world, refresh tracked collisions, run deferred actions, and tick temporary ignores.
---@param dt number Delta time in seconds.
---@return nil
function physics:update(dt)
    self.world:update(dt)
    self.collisions:refresh(self.world)

    -- Swap the queue out first so deferred actions may safely defer again for the next step.
    local actions = self.deferredActions
    self.deferredActions = {}
    for _, action in ipairs(actions) do
        action()
    end

    for i = #self.temporaryIgnores, 1, -1 do
        local entry = self.temporaryIgnores[i]
        entry.remaining = entry.remaining - dt
        if entry.remaining <= 0 or entry.a:isDestroyed() or entry.b:isDestroyed() then
            table.remove(self.temporaryIgnores, i)
        end
    end
end

---Return the collider wrapper stored on a fixture, or nil for sensors' Hitbox/HurtBox data.
---@param fixture love.Fixture
---@return collider?
local function fixtureCollider(fixture)
    local col = fixture:getUserData()
    if type(col) == "table" and col.hasTag then
        return col
    end
    return nil
end

---Create a new Physics instance wrapping the given Box2D world and install its contact callbacks.
---Box2D allows one callback set per world, so begin/end contacts forward to `contactListener`.
---@param world love.World
---@return physics
function physics.new(world)
    local self = setmetatable({}, physics)
    self.world = world
    self.ignoreRules = {}
    self.temporaryIgnores = {}
    self.heldIgnores = {}
    self.deferredActions = {}
    self.collisions = Collision.newTracker()
    self.contactListener = nil
    physicsIgnore.apply(self)

    world:setCallbacks(function(fixtureA, fixtureB)
        if self.contactListener then
            self.contactListener:beginContact(fixtureA, fixtureB)
        end
    end, function(fixtureA, fixtureB)
        if self.contactListener then
            self.contactListener:endContact(fixtureA, fixtureB)
        end
    end, function(fixtureA, fixtureB, contact)
        local colA = fixtureCollider(fixtureA)
        local colB = fixtureCollider(fixtureB)
        if not colA or not colB then
            return
        end
        if
            self:shouldIgnoreCollision(colA, colB)
            or not Height.shouldCollide(colA, colB)
            or Height.tryTopBounce(self, colA, colB, fixtureA, fixtureB)
        then
            contact:setEnabled(false)
        end
    end)

    return self
end

return physics
