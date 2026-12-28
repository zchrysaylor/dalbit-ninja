---Optional ground shadow drawn beneath a Vessel in the pre-world shadow pass.
---@class VesselShadowConfig
---@field sprite love.Image Pixel-art shadow sprite.
---@field offsetX? number Horizontal offset from body center. Defaults to 0.
---@field offsetY? number Vertical offset from body center. Defaults to `sortOffsetY`.
---@field alpha? number Base shadow opacity in [0, 1]. Defaults to 0.35.
---@field scale? number Base shadow draw scale. Defaults to 1.

---@class VesselShadow
---@field sprite love.Image Pixel-art shadow sprite.
---@field offsetX number Horizontal offset from body center.
---@field offsetY number Vertical offset from body center.
---@field alpha number Base shadow opacity in [0, 1].
---@field scale number Base shadow draw scale.

---Optional foreground overhang sprite sorted independently from the Vessel's base (e.g. a doorway
---arch or roof so actors can step inside in front of the interior while ducking beneath the lintel).
---Always draws the full static image aligned to the owner's origin, ignoring `owner.animations`.
---@class VesselOverhangConfig
---@field sprite love.Image Foreground overhang image aligned to the same origin as `spriteSheet`.
---@field sortOffsetY? number Y-sort offset from body center. Defaults to the Vessel's `sortOffsetY`.

---Additional solid box fixture attached to the Vessel's physics body in body-local coordinates.
---@class VesselExtraCollider
---@field offsetX? number Horizontal offset from body center. Defaults to 0.
---@field offsetY? number Vertical offset from body center. Defaults to 0.
---@field width number Rectangle width in pixels.
---@field height number Rectangle height in pixels.
---@field sensor? boolean Optional sensor override for this fixture (defaults to `VesselDef.sensor`).

---@class VesselOverhang
---@field owner Vessel Owning Vessel.
---@field sprite love.Image Foreground overhang image.
---@field sortOffsetY number Y-sort offset from body center.
---@field drawId integer Monotonic draw ID for deterministic depth tie-breaking.
---@field getSortY fun(self: VesselOverhang): number
---@field isRemoved fun(self: VesselOverhang): boolean
---@field drawShadow fun(self: VesselOverhang): nil
---@field draw fun(self: VesselOverhang): nil

---Transparent frame margins shared by every pose, including horizontal mirrors.
---@class OcclusionInsets
---@field left number
---@field top number
---@field right number
---@field bottom number

---Shared construction options for every Vessel subclass.
---@class VesselDef
---@field uid? string Stable map instance ID.
---@field instanceProps? table<string, any> Per-instance data, owned by the Vessel. Defaults to `{}`.
---@field x number Spawn X position.
---@field y number Spawn Y position.
---@field width number Sprite frame width.
---@field height number Sprite frame height.
---@field colliderWidth? number Physics body width. Defaults to `width - 2` (0 with `noCollider`).
---@field colliderHeight? number Physics body height. Defaults to `height` (0 with `noCollider`).
---@field originX? number Sprite draw origin X. Defaults to half frame or image width.
---@field originY? number Sprite draw origin Y. Defaults to half frame or image height.
---@field occlusionInsets? OcclusionInsets Transparent padding excluded from depth comparisons.
---@field drawOffsetX? number Visual X offset from body center. Defaults to 0.
---@field drawOffsetY? number Visual Y offset from body center. Defaults to 0.
---@field sortOffsetY? number Y-sort offset from body center. Defaults to `colliderHeight / 2`.
---@field elevation? number Height in pixels of the supporting surface. Defaults to 0.
---@field z? number Height in pixels above `elevation`. Defaults to 0.
---@field zHeight? number Physical vertical height in pixels. Defaults to `height` (`Soul` overrides to 14; `Husk` overrides to `max(1, floor(height / 2))`).
---@field supportId? integer Supporting surface or cluster ID, or nil on ground.
---@field shadow? VesselShadowConfig Optional ground shadow config.
---@field overhang? VesselOverhangConfig Optional independently Y-sorted foreground overhang.
---@field spriteSheet love.Image Sprite sheet image.
---@field physics? physics Physics world wrapper (omitted when `inert = true`).
---@field inert? boolean When true, creates a visual-only preview Vessel with no Box2D body or sensors.
---@field noCollider? boolean When true, skips the Box2D body so actors pass through (e.g. logs, floor clutter).
---@field shape? "rectangle"|"octagon" Collider shape. Defaults to "octagon".
---@field extraColliders? VesselExtraCollider[] Optional additional solid box fixtures on the body.
---@field bodyType? love.BodyType Physics body type. Defaults to "dynamic".
---@field density? number Primary fixture density. Defaults to 1.
---@field group? number Collision filter group.
---@field sensor? boolean Whether the body fixture overlaps without pushing other bodies.
---@field tags? string[] Metadata tags (semantic/catalog; independent of physics), stored on `Vessel.tags`.
---@field colliderTags? ColliderTag[] Box2D collider tags added to the primary collider.
---@field linearDamping? number Body drag amount.
---@field team? string Allegiance (`Damage.TEAMS`); hitboxes never damage their own team.
---@field rotation? number Draw rotation in radians.
---@field scale? number Draw scale.

---Abstract base class for every object placed in the world (`inert` and `noCollider` Vessels have no Box2D body).
---Owns the optional collider, position sync, removal lifecycle, state machine delegation, and sprite drawing.
---Construction is two-phase (see `Vessel.new`): `init` assigns fields, then build hooks run on the
---fully initialized object.
---@class Vessel
---@field INITIAL_STATE string Class field: state entered once construction finishes. Concrete classes set it.
---@field uid? string Stable map instance ID, or nil when not spawned from a map record.
---@field instanceProps table<string, any> Per-instance data: scantling defaults overlaid with map `props`.
---@field x number Current X position, synced from the physics body.
---@field y number Current Y position, synced from the physics body.
---@field width number Sprite frame width.
---@field height number Sprite frame height.
---@field colliderWidth number Physics body width.
---@field colliderHeight number Physics body height.
---@field originX? number Sprite draw origin X; nil falls back to half frame or image width.
---@field originY? number Sprite draw origin Y; nil falls back to half frame or image height.
---@field occlusionInsets? OcclusionInsets Transparent padding excluded from depth comparisons.
---@field drawOffsetX number Visual X offset from body center.
---@field drawOffsetY number Visual Y offset from body center.
---@field sortOffsetY number Y-sort offset from body center.
---@field drawId integer Monotonic creation ID for deterministic depth tie-breaking.
---@field elevation number Height in pixels of the supporting surface.
---@field z number Height in pixels above `elevation`.
---@field vz number Vertical velocity in pixels/sec while airborne.
---@field prevWorldZ? number Previous tick's `worldZ`, recorded by `Height.updateVertical` for top-bounce checks.
---@field isAirborne boolean True while gravity controls `z` (jumping or falling off a ledge).
---@field zHeight number Physical vertical height in pixels.
---@field baseZHeight number Unimmersed physical vertical height in pixels (restored when leaving deep water).
---@field surfaceKind string Current gameplay surface kind (`"ground"`, `"air"`, `"water"`, `"deepWater"`, `"ice"`, `"hazard"`).
---@field immersionDepth number Current water immersion depth in pixels.
---@field immersionBobY number Current immersion bob offset in pixels.
---@field shadowAlphaFactor number Multiplier applied to shadow opacity (e.g. 0.5 while deep-water immersed).
---@field supportId? integer Supporting surface or cluster ID, or nil on ground.
---@field supportPlatform? PlatformRecord Platform deck currently beneath this Vessel, if any.
---@field platform? {width: number, height: number, thickness: number, surfaceOnly: boolean} Walkable deck descriptor (Husk).
---@field hurtbox? HurtBox Optional damage receiver (Soul).
---@field interactPrompt? string Optional prompt label shown when this Vessel can be interacted with.
---@field getInteractPrompt? fun(self: Vessel): string? Optional hook returning the interaction prompt label.
---@field canInteract? fun(self: Vessel, interactor?: Vessel): boolean Optional hook gating whether this Vessel can be interacted with.
---@field canDealDamage? fun(self: Vessel): boolean Optional hook gating whether this Vessel's hitboxes deal damage.
---@field canTakeDamage? fun(self: Vessel): boolean Optional hook gating whether this Vessel can receive damage.
---@field getSightZ? fun(self: Vessel): number Optional hook returning the sight height used for `Combat` LoS checks.
---@field getHitDirection? fun(self: Vessel): number?, number? Optional hook returning the knockback direction vector.
---@field _initializing? boolean True only while `Vessel.new` runs the `init` chain.
---@field groundEffect? boolean Flat floor prop drawn above the ground under every actor (Husk).
---@field walkableTop? boolean Solid prop whose top can be jumped onto (Husk).
---@field bounceable? boolean Whether airborne actors rebound off this Vessel's top (Husk).
---@field onPropBounce? fun(self: Vessel) Optional hook called when this Vessel rebounds off a bounceable prop.
---@field shadow? VesselShadow Optional normalized ground shadow.
---@field overhang? VesselOverhang Optional independently Y-sorted foreground overhang.
---@field spriteSheet love.Image Sprite sheet image.
---@field collider? collider Primary physics collider (`nil` for `inert` or `noCollider` Vessels).
---@field linearDamping? number Body drag amount.
---@field team? string Allegiance (`Damage.TEAMS`); hitboxes never damage their own team.
---@field tags string[] Metadata tags (always set, even for `inert` or `noCollider` Vessels).
---@field rotation number Draw rotation in radians.
---@field scale number Draw scale.
---@field animations? {current: any} Animation set; `current` is drawn when present.
---@field stateMachine StateMachine Entity behavior machine.
---@field pendingRemoval boolean Whether this Vessel is hidden and waiting for cleanup.
---@field destroyed boolean Whether this Vessel's physics body has been destroyed.
local Vessel = {}
Vessel.__index = Vessel

local nextDrawId = 0
local DEFAULT_SHADOW_ALPHA = 0.35
-- Softens shadow opacity as `z` rises above the supporting surface (scale stays integer-crisp).
local SHADOW_Z_ALPHA_FALLOFF = 0.04
-- Immersion crest band height in world pixels and palette-cyan tint (alpha = blend amount).
local IMMERSION_CREST_HEIGHT = 1
local IMMERSION_CREST_COLOR = { 164 / 255, 221 / 255, 219 / 255, 0.6 }

---Draw the Vessel's current animation frame (or static sprite) at `(drawX, drawY)`.
---@param vessel Vessel
---@param drawX number
---@param drawY number
---@return nil
local function drawVesselFrame(vessel, drawX, drawY)
    if vessel.animations and vessel.animations.current then
        vessel.animations.current:draw(
            vessel.spriteSheet,
            drawX,
            drawY,
            vessel.rotation,
            vessel.scale,
            vessel.scale,
            vessel.originX or (vessel.width / 2),
            vessel.originY or (vessel.height / 2)
        )
        return
    end

    love.graphics.draw(
        vessel.spriteSheet,
        drawX,
        drawY,
        vessel.rotation,
        vessel.scale,
        vessel.scale,
        vessel.originX or (vessel.spriteSheet:getWidth() / 2),
        vessel.originY or (vessel.spriteSheet:getHeight() / 2)
    )
end

---@param self VesselOverhang
---@return number
local function overhangGetSortY(self)
    return self.owner.y + self.sortOffsetY
end

---@param self VesselOverhang
---@return boolean
local function overhangIsRemoved(self)
    return self.owner:isRemoved()
end

---@return nil
local function overhangDrawShadow() end

---@param self VesselOverhang
---@return nil
local function overhangDraw(self)
    local owner = self.owner
    if owner:isRemoved() then
        return
    end

    local drawX, drawY = owner:getDrawPosition()
    love.graphics.draw(
        self.sprite,
        drawX,
        drawY,
        owner.rotation,
        owner.scale,
        owner.scale,
        owner.originX or (self.sprite:getWidth() / 2),
        owner.originY or (self.sprite:getHeight() / 2)
    )
end

---Set the position of the vessel's physics body (or visual coordinates when inert).
---When backed by a collider, `self.x`/`self.y` are not updated until `syncPosition()` runs.
---@param x number
---@param y number
---@return nil
function Vessel:setPosition(x, y)
    if self.collider then
        self.collider:setPosition(x, y)
    else
        self.x, self.y = x, y
    end
end

---Return the vessel's current physics body position (or visual coordinates when inert).
---@return number x
---@return number y
function Vessel:getPosition()
    if self.collider then
        return self.collider:getPosition()
    end
    return self.x, self.y
end

---Set the linear velocity of the vessel's physics body.
---@param vx number
---@param vy number
---@return nil
function Vessel:setLinearVelocity(vx, vy)
    if self.collider then
        self.collider:setLinearVelocity(vx, vy)
    end
end

---Get the linear velocity of the vessel's physics body.
---@return number vx
---@return number vy
function Vessel:getLinearVelocity()
    if self.collider then
        return self.collider:getLinearVelocity()
    end
    return 0, 0
end

---Sync self.x/self.y from the physics body position.
---Must be called each frame after the physics world steps.
---@return nil
function Vessel:syncPosition()
    if self:isRemoved() or not self.collider then
        return
    end

    self.x, self.y = self.collider:getPosition()
end

---Return whether this Vessel carries metadata `tag`.
---@param tag string
---@return boolean
function Vessel:hasTag(tag)
    Physics.assertMetadataTag(tag)
    return Tag.has(self.tags, tag)
end

---Return whether this Vessel's live primary collider carries Box2D collider `tag`.
---@param tag ColliderTag
---@return boolean
function Vessel:hasColliderTag(tag)
    Physics.assertColliderTag(tag)
    return self.collider ~= nil and not self.collider:isDestroyed() and self.collider:hasTag(tag)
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
    if self.collider then
        self.collider:setLinearVelocity(0, 0)
        self.collider:removeAllTags()
        self.collider.body:setActive(false)
    end
end

---Destroy the underlying physics body.
---@return nil
function Vessel:destroy()
    if self.destroyed then
        return
    end

    self.destroyed = true
    if self.collider then
        self.collider:destroy()
    end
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
    assert(not self._initializing, "Vessel:changeState cannot be called inside init()")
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

---Return the world Y coordinate used for depth sorting (default: bottom edge of the collider).
---@return number
function Vessel:getSortY()
    return self.y + self.sortOffsetY
end

---Return the world-space draw coordinates, decoupling visual offsets and height from the ground body.
---@return number drawX
---@return number drawY
function Vessel:getDrawPosition()
    return self.x + self.drawOffsetX, self.y + self.drawOffsetY - self.elevation - self.z
end

---Draw this Vessel's ground shadow at `(x, y - drawElev)`, ignoring `z` and visual draw offsets
---so airborne motion or shake keeps the shadow anchored on the supporting surface.
---Pass optional `targetElev` and `extraDrop` to draw a projected overhang drop-shadow onto a lower surface.
---Callers (such as `TileRenderer`) should wrap the pass in `Util.safeDraw` to restore graphics color.
---@param targetElev? number Surface elevation in pixels (defaults to `self.elevation`).
---@param extraDrop? number Additional drop distance in pixels used for alpha attenuation (defaults to 0).
---@return nil
function Vessel:drawShadow(targetElev, extraDrop)
    local shadow = self.shadow
    if not shadow or self:isRemoved() then
        return
    end

    local drawElev = targetElev ~= nil and targetElev or self.elevation
    local heightAbove = math.max(0, self.z) + math.max(0, extraDrop or 0)
    local drawX = self.x + shadow.offsetX
    local drawY = self.y + shadow.offsetY - drawElev
    local zAlpha = 1 / (1 + heightAbove * SHADOW_Z_ALPHA_FALLOFF)

    love.graphics.setColor(1, 1, 1, shadow.alpha * zAlpha * (self.shadowAlphaFactor or 1))
    love.graphics.draw(
        shadow.sprite,
        drawX,
        drawY,
        0,
        shadow.scale,
        shadow.scale,
        math.floor(shadow.sprite:getWidth() / 2),
        math.floor(shadow.sprite:getHeight() / 2)
    )
end

---Draw this Vessel's sprite at its draw position.
---When immersed (`immersionDepth > 0`), sinks the draw origin by `immersionDepth + immersionBobY`,
---clips fragments below the waterline with `GShaders.immersion`, and optionally applies a solid-white
---hit flash via `uWhiteout` instead of swapping to `GShaders.whiteout`.
---@param whiteout? boolean Paint the sprite solid white while preserving alpha.
---@return nil
function Vessel:drawSprite(whiteout)
    if self:isRemoved() then
        return
    end

    local drawX, baseDrawY = self:getDrawPosition()
    local depth = self.immersionDepth or 0

    if depth > 0 then
        local drawY = baseDrawY + depth + (self.immersionBobY or 0)
        local waterlineWorldY = self.y + self.sortOffsetY - self.elevation - self.z
        Util.safeDraw(function()
            local canvas = love.graphics.getCanvas()
            local dpiScale = canvas and canvas:getDPIScale() or love.graphics.getDPIScale()
            local _, logicalClipY = love.graphics.transformPoint(drawX, waterlineWorldY)
            local _, logicalCrestTopY = love.graphics.transformPoint(drawX, waterlineWorldY - IMMERSION_CREST_HEIGHT)
            local clipY = logicalClipY * dpiScale
            local crestHeight = math.max(0, clipY - logicalCrestTopY * dpiScale)
            local shader = GShaders.immersion
            shader:send("uClipY", clipY)
            shader:send("uCrestHeight", crestHeight)
            shader:send("uCrestColor", IMMERSION_CREST_COLOR)
            shader:send("uWhiteout", whiteout and 1 or 0)
            love.graphics.setShader(shader)
            drawVesselFrame(self, drawX, drawY)
        end)
        return
    end

    if whiteout then
        Util.safeDraw(function()
            love.graphics.setShader(GShaders.whiteout)
            drawVesselFrame(self, drawX, baseDrawY)
        end)
        return
    end

    drawVesselFrame(self, drawX, baseDrawY)
end

---Draw this Vessel at its draw position using its current animation frame when available.
---@return nil
function Vessel:draw()
    self:drawSprite(false)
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

    self._initializing = true
    self:init(def)
    self._initializing = nil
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
    assert(def.inert or def.physics, "Vessel must have a physics instance unless inert")
    assert(def.spriteSheet, "Vessel must have a spriteSheet")

    self.uid = def.uid
    self.instanceProps = def.instanceProps or {}
    self.x = def.x
    self.y = def.y
    self.width = def.width
    self.height = def.height
    if def.noCollider then
        self.colliderWidth = def.colliderWidth or 0
        self.colliderHeight = def.colliderHeight or 0
    else
        self.colliderWidth = def.colliderWidth or (def.width - 2)
        self.colliderHeight = def.colliderHeight or def.height
    end
    self.originX = def.originX
    self.originY = def.originY
    self.occlusionInsets = def.occlusionInsets
    self.drawOffsetX = def.drawOffsetX or 0
    self.drawOffsetY = def.drawOffsetY or 0
    self.sortOffsetY = def.sortOffsetY or (self.colliderHeight / 2)
    nextDrawId = nextDrawId + 1
    self.drawId = nextDrawId
    self.elevation = def.elevation or 0
    self.z = def.z or 0
    self.vz = 0
    self.isAirborne = false
    self.zHeight = def.zHeight or def.height
    self.baseZHeight = self.zHeight
    self.surfaceKind = "ground"
    self.immersionDepth = 0
    self.immersionBobY = 0
    self.shadowAlphaFactor = 1
    self.supportId = def.supportId
    if def.shadow then
        assert(def.shadow.sprite, "Vessel shadow must have a sprite")
        self.shadow = {
            sprite = def.shadow.sprite,
            offsetX = def.shadow.offsetX or 0,
            offsetY = def.shadow.offsetY or self.sortOffsetY,
            alpha = def.shadow.alpha or DEFAULT_SHADOW_ALPHA,
            scale = def.shadow.scale or 1,
        }
    end
    if def.overhang then
        assert(def.overhang.sprite, "Vessel overhang must have a sprite")
        nextDrawId = nextDrawId + 1
        self.overhang = {
            owner = self,
            sprite = def.overhang.sprite,
            sortOffsetY = def.overhang.sortOffsetY or self.sortOffsetY,
            drawId = nextDrawId,
            getSortY = overhangGetSortY,
            isRemoved = overhangIsRemoved,
            drawShadow = overhangDrawShadow,
            draw = overhangDraw,
        }
    end
    self.spriteSheet = def.spriteSheet
    self.rotation = def.rotation or 0
    self.scale = def.scale or 1
    self.team = def.team
    self.tags = Tag.merge(def.tags)
    for i = 1, #self.tags do
        Physics.assertMetadataTag(self.tags[i])
    end
    if self.team then
        Damage.assertValidTeam(self.team)
    end
    self.pendingRemoval = false
    self.destroyed = false

    self.linearDamping = def.linearDamping
    assert(
        not (def.noCollider and def.colliderTags and #def.colliderTags > 0),
        "Vessel with noCollider cannot specify colliderTags"
    )
    if not def.inert and not def.noCollider then
        self.collider = def.physics:collider(def.x, def.y, {
            width = self.colliderWidth,
            height = self.colliderHeight,
            shape = def.shape or "octagon",
            bodyType = def.bodyType or "dynamic",
            bevel = 3,
            density = def.density,
            group = def.group,
            sensor = def.sensor,
        })
        if def.extraColliders then
            for i = 1, #def.extraColliders do
                local box = def.extraColliders[i]
                local boxSensor = box.sensor
                if boxSensor == nil then
                    boxSensor = def.sensor
                end
                self.collider:addBox({
                    offsetX = box.offsetX,
                    offsetY = box.offsetY,
                    width = box.width,
                    height = box.height,
                    group = def.group,
                    sensor = boxSensor,
                })
            end
        end
        if def.colliderTags then
            self.collider:addTags(unpack(def.colliderTags))
        end
        self.collider.owner = self

        if self.linearDamping then
            self.collider:setLinearDamping(self.linearDamping)
        end
    end
end

return Vessel
