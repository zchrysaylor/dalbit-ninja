---Shared construction options for every Vessel subclass.
---@class VesselDef
---@field x number Spawn X position.
---@field y number Spawn Y position.
---@field width number Sprite and body width.
---@field height number Sprite and body height.
---@field spriteSheet love.Image Sprite sheet image.
---@field physics physics Physics world wrapper.
---@field shape? "rectangle"|"octagon" Collider shape. Defaults to "octagon".
---@field bodyType? love.BodyType Physics body type. Defaults to "dynamic".
---@field group? number Collision filter group.
---@field sensor? boolean Whether the body fixture overlaps without pushing other bodies.
---@field tags? string[] Collider tag names.
---@field linearDamping? number Body drag amount.
---@field team? string Allegiance (`Damage.TEAMS`); hitboxes never damage their own team.
---@field rotation? number Draw rotation in radians.
---@field scale? number Draw scale.

---Abstract base class for every Box2D-backed object in the world.
---Owns the collider, position sync, removal lifecycle, state machine delegation, and centered sprite drawing.
---Construction is two-phase (see `Vessel.new`): `init` assigns fields, then build hooks run on the
---fully initialized object.
---@class Vessel
---@field INITIAL_STATE string Class field: state entered once construction finishes. Concrete classes set it.
---@field x number Current X position, synced from the physics body.
---@field y number Current Y position, synced from the physics body.
---@field width number Sprite and body width.
---@field height number Sprite and body height.
---@field spriteSheet love.Image Sprite sheet image.
---@field collider collider Primary physics collider.
---@field linearDamping? number Body drag amount.
---@field team? string Allegiance (`Damage.TEAMS`); hitboxes never damage their own team.
---@field rotation number Draw rotation in radians.
---@field scale number Draw scale.
---@field animations? {current: any} Animation set; `current` is drawn when present.
---@field stateMachine StateMachine Entity behavior machine.
---@field pendingRemoval boolean Whether this Vessel is hidden and waiting for cleanup.
---@field destroyed boolean Whether this Vessel's physics body has been destroyed.
local Vessel = {}
Vessel.__index = Vessel

---Set the position of the vessel's physics body.
---@param x number
---@param y number
---@return nil
function Vessel:setPosition(x, y)
    self.collider:setPosition(x, y)
end

---Return the vessel's current physics body position.
---@return number x
---@return number y
function Vessel:getPosition()
    return self.collider:getPosition()
end

---Set the linear velocity of the vessel's physics body.
---@param vx number
---@param vy number
---@return nil
function Vessel:setLinearVelocity(vx, vy)
    self.collider:setLinearVelocity(vx, vy)
end

---Get the linear velocity of the vessel's physics body.
---@return number vx
---@return number vy
function Vessel:getLinearVelocity()
    return self.collider:getLinearVelocity()
end

---Sync self.x/self.y from the physics body position.
---Must be called each frame after the physics world steps.
---@return nil
function Vessel:syncPosition()
    if self:isRemoved() then
        return
    end

    self.x, self.y = self.collider:getPosition()
end

---Return whether this Vessel is no longer participating in gameplay.
---@return boolean
function Vessel:isRemoved()
    return self.pendingRemoval or self.destroyed
end

---Disable gameplay participation until the owning Realm removes and destroys this Vessel.
---@return nil
function Vessel:markForRemoval()
    if self:isRemoved() then
        return
    end

    self.pendingRemoval = true
    self.collider:setLinearVelocity(0, 0)
    self.collider:removeAllTags()
    self.collider.body:setActive(false)
end

---Destroy the underlying physics body.
---@return nil
function Vessel:destroy()
    if self.destroyed then
        return
    end

    self.destroyed = true
    self.collider:destroy()
end

---Build the animation set. No-op by default; subclasses override.
---Runs after the full `init` chain, so overrides may read any instance field.
---@return nil
function Vessel:createAnimations() end

---Build the state machine.
---Subclasses override this to register their own state factories.
---Runs after the full `init` chain, so overrides may read any instance field.
---@return nil
function Vessel:createStateMachine()
    self.stateMachine = StateMachine.new()
end

---Transition this Vessel to a new state.
---@param state string State key (e.g. "idle", "walk")
---@param opts? table Optional options.
---@return nil
function Vessel:changeState(state, opts)
    self.stateMachine:changeState(state, opts)
end

---Advance the active animation and delegated entity state.
---@param dt number Delta time in seconds
---@return nil
function Vessel:update(dt)
    if self:isRemoved() then
        return
    end

    if self.animations and self.animations.current then
        self.animations.current:update(dt)
    end
    self.stateMachine:update(dt)
end

---Delegate post-physics checks to the active state after physics has stepped and positions are synced.
---@param dt number Delta time in seconds
---@return nil
function Vessel:postPhysicsUpdate(dt)
    if self:isRemoved() then
        return
    end

    self.stateMachine:postPhysicsUpdate(dt)
end

---Draw this Vessel centered at (x, y), using its current animation frame when available.
---@return nil
function Vessel:draw()
    if self:isRemoved() then
        return
    end

    if self.animations and self.animations.current then
        self.animations.current:draw(
            self.spriteSheet,
            self.x,
            self.y, -- body center position
            self.rotation,
            self.scale, -- scaleX
            self.scale, -- scaleY
            self.width / 2, -- originX: centered (half of sprite width)
            self.height / 2 -- originY: centered (half of sprite height)
        )
        return
    end

    love.graphics.draw(
        self.spriteSheet,
        self.x,
        self.y,
        self.rotation,
        self.scale,
        self.scale,
        self.spriteSheet:getWidth() / 2,
        self.spriteSheet:getHeight() / 2
    )
end

---Construct a concrete Vessel subclass. Vessel itself is abstract and never instantiated directly.
---Order: `init` chain (fields only) -> `createAnimations` -> `createStateMachine` ->
---enter `INITIAL_STATE`. Overridable hooks therefore never see a half-initialized object.
---@generic T : Vessel
---@param def VesselDef
---@param class T Concrete class metatable.
---@return T
function Vessel.new(def, class)
    assert(class and class ~= Vessel, "Vessel.new requires a concrete subclass")
    assert(class.INITIAL_STATE, "Vessel subclass must define INITIAL_STATE")
    local self = setmetatable({}, class)

    self:init(def)
    self:createAnimations()
    self:createStateMachine()
    self:changeState(self.INITIAL_STATE)

    return self
end

---Assign base Vessel fields and create the physics collider.
---Subclass `init` methods call this first. Only assign state here; do not enter states or rely on
---overridable hooks.
---@param def VesselDef
---@return nil
function Vessel:init(def)
    assert(def.physics, "Vessel must have a physics instance")
    assert(def.spriteSheet, "Vessel must have a spriteSheet")

    self.x = def.x
    self.y = def.y
    self.width = def.width
    self.height = def.height
    self.spriteSheet = def.spriteSheet
    self.rotation = def.rotation or 0
    self.scale = def.scale or 1
    self.team = def.team
    if self.team then
        Damage.assertValidTeam(self.team)
    end
    self.pendingRemoval = false
    self.destroyed = false

    self.collider = def.physics:collider(def.x, def.y, {
        width = def.width - 2,
        height = def.height,
        shape = def.shape or "octagon",
        bodyType = def.bodyType or "dynamic",
        bevel = 3,
        group = def.group,
        sensor = def.sensor,
    })
    if def.tags then
        self.collider:addTags(unpack(def.tags))
    end
    self.collider.owner = self

    self.linearDamping = def.linearDamping
    if self.linearDamping then
        self.collider:setLinearDamping(self.linearDamping)
    end
end

return Vessel
