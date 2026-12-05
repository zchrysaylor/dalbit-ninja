--- Factory and instance methods for Box2D colliders. Owns the Box2D world.
local shapes = require("src.engine.shapes")

local COLLIDE_WITH_ALL_CATEGORIES = 0xFFFF

---@class physics
---@field world love.World
local physics = {}
physics.__index = physics

---Thin wrapper around a Box2D body/shape/fixture triple with a tag system.
---@class collider
---@field body love.Body
---@field shape love.Shape
---@field fixture love.Fixture
---@field owner table The object that owns this collider
---@field tags table<string, boolean>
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

---Add one or more string tags to this collider.
---@param ... string Tag names
---@return nil
function collider:addTags(...)
    for _, tag in ipairs({ ... }) do
        if tag then
            self.tags[tag] = true
        end
    end
end

---Remove one or more string tags from this collider.
---@param ... string Tag names
---@return nil
function collider:removeTags(...)
    for _, tag in ipairs({ ... }) do
        if tag then
            self.tags[tag] = nil
        end
    end
end

---Remove all tags from this collider.
---@return nil
function collider:removeAllTags()
    self.tags = {}
end

---Return true if this collider has the given tag.
---@param tag string
---@return boolean
function collider:hasTag(tag)
    return self.tags[tag] == true
end

---@class SensorFilterOpts
---@field category integer Fixture category bits.
---@field mask integer Categories this sensor overlaps.
---@field userData any Data stored on the fixture (e.g. the owning Hitbox).

---Attach a massless sensor fixture with the given shape to this collider's body.
---Sensors report overlaps through world contact callbacks but never push bodies apart.
---Their filter group is 0 so the body's pass-through group does not suppress sensor contacts.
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
    local shape = shapes.arc(
        opts.dirX,
        opts.dirY,
        opts.radius,
        opts.spread,
        opts.backOffset,
        opts.offsetX,
        opts.offsetY
    )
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
    local shape = love.physics.newRectangleShape(
        opts.offsetX or 0,
        opts.offsetY or 0,
        opts.width,
        opts.height
    )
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

---Create a new collider in the physics world.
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
    else -- "rectangle" default
        physicsShape = shapes.rectangle(width, height)
    end

    local fixture = love.physics.newFixture(body, physicsShape, density)
    -- TODO: can later be defined in a vessel tag (i.e. tag "bouncy" sets restitution to a certain number)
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
        tags = {},
    }, collider)

    -- Registers the returned collider as the fixture's user data so spatial
    -- queries can recover this wrapper from raw Box2D fixtures.
    fixture:setUserData(physicsCollider)

    return physicsCollider
end

---Create a new Physics instance wrapping the given Box2D world.
---@param world love.World
---@return physics
function physics.new(world)
    local self = setmetatable({}, physics)
    self.world = world
    return self
end

return physics
