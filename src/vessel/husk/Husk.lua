local Vessel = require("src.vessel.Vessel")

---@class HuskPlatformDef
---@field width number Walkable deck width in ground-plane pixels.
---@field height number Walkable deck height in ground-plane pixels.
---@field thickness? number Deck underside thickness in pixels (defaults to 4).
---@field surfaceOnly? boolean When true (default), actors walking underneath do not snap up onto the deck.

---@class HuskDef : VesselDef
---@field animOpts? {frames: string, row: integer, interval: number, paused?: boolean} Optional animation config.
---@field platform? HuskPlatformDef Optional surface-only platform deck descriptor (e.g. bridges).
---@field groundEffect? boolean Flat floor prop drawn above the ground under every actor, excluded from body occlusion.
---@field walkableTop? boolean Solid prop whose top (`elevation + zHeight`) can be jumped onto (no auto-climb).
---@field bounceable? boolean Whether actors bounce off this prop. Defaults to true for solid non-platform props.

---Static or lightly animated world object (Challacade's "Prop").
---Concrete (`Husk.new`) and subclassable (`Projectile`).
---`zHeight` defaults to `math.max(1, math.floor(height / 2))` when omitted.
---`platform` holds the normalized `{ width, height, thickness, surfaceOnly }` deck descriptor when provided.
---@class Husk : Vessel
---@field animOpts? {frames: string, row: integer, interval: number, paused?: boolean}
---@field grid? any Only set when animOpts is provided
---@field overlayQuad? love.Quad Optional layered quad drawn in the same sort slot.
local Husk = {}
Husk.__index = Husk
setmetatable(Husk, { __index = Vessel })

Husk.INITIAL_STATE = HuskIdleState.STATE_NAME

---Build the Anim8 grid and animation from self.animOpts.
---No-op if animOpts is nil (static sprite mode).
---@return nil
function Husk:createAnimations()
    if not self.animOpts then
        return
    end

    self.grid = Anim8.newGrid(self.width, self.height, self.spriteSheet:getWidth(), self.spriteSheet:getHeight())
    local animation = Anim8.newAnimation(self.grid(self.animOpts.frames, self.animOpts.row), self.animOpts.interval)
    self.animations = { current = animation }
end

---Build the state machine with an "idle" state.
---Overrides Vessel:createStateMachine(); subclasses may override to register additional states.
---@return nil
function Husk:createStateMachine()
    self.stateMachine = StateMachine.new({
        [HuskIdleState.STATE_NAME] = function()
            return HuskIdleState.new(self)
        end,
    })
end

---No-op for non-interactable husks.
---@param interactor? Vessel Vessel that triggered the interaction.
---@return nil
function Husk:interact(interactor) end

---Return whether this Husk currently has a live collider that Souls collide with.
---False once removed, deactivated (`body:setActive(false)`) or retagged to something Souls ignore.
---@return boolean
function Husk:blocksSouls()
    local collider = self.collider
    return not self:isRemoved()
        and collider ~= nil
        and not collider:isDestroyed()
        and collider.body:isActive()
        and not Physics.colliderIgnores(collider, "soul")
end

---Draw this Husk and any optional layered `overlayQuad` in the same sort slot.
---@return nil
function Husk:draw()
    Vessel.draw(self)
    if self.overlayQuad and not self:isRemoved() then
        local drawX, drawY = self:getDrawPosition()
        love.graphics.draw(
            self.spriteSheet,
            self.overlayQuad,
            drawX,
            drawY,
            self.rotation,
            self.scale,
            self.scale,
            self.originX or (self.width / 2),
            self.originY or (self.height / 2)
        )
    end
end

---Assign Husk fields on top of `Vessel:init`. Fields only.
---Explicit `colliderTags` replaces the `"solid"` default (e.g. projectiles, effects).
---@param def HuskDef
---@return nil
function Husk:init(def)
    local vesselDef = Util.shallowCopy(def)
    vesselDef.shape = def.shape or "rectangle"
    vesselDef.bodyType = def.bodyType or "static"
    if def.noCollider then
        assert(not (def.colliderTags and #def.colliderTags > 0), "noCollider Husk cannot specify colliderTags")
        vesselDef.colliderTags = nil
    else
        vesselDef.colliderTags = def.colliderTags and Tag.merge(def.colliderTags) or { "solid" }
    end
    vesselDef.zHeight = def.zHeight or math.max(1, math.floor(def.height / 2))

    local soulIgnored = not def.noCollider and Physics.tagsIgnore("soul", vesselDef.colliderTags)
    local hasBlockingExtra = false
    if not def.noCollider and not soulIgnored and def.extraColliders then
        for i = 1, #def.extraColliders do
            local box = def.extraColliders[i]
            local boxSensor = def.sensor
            if box.sensor ~= nil then
                boxSensor = box.sensor
            end
            if not boxSensor then
                hasBlockingExtra = true
                break
            end
        end
    end

    local groundEffect = def.groundEffect == true
    local walkableTop = def.walkableTop == true
    assert(
        not (groundEffect and ((not def.noCollider and not def.sensor and not soulIgnored) or hasBlockingExtra)),
        "groundEffect Husk cannot have a solid collider that blocks Souls"
    )
    assert(
        not (groundEffect and (walkableTop or def.platform or def.overhang)),
        "groundEffect Husk cannot combine with walkableTop, platform or overhang"
    )
    assert(
        not (walkableTop and (def.noCollider or def.sensor or soulIgnored)),
        "walkableTop Husk needs a solid collider that blocks Souls"
    )
    assert(not (walkableTop and def.platform), "walkableTop Husk cannot also be a platform")
    assert(not (walkableTop and def.bounceable == true), "walkableTop Husk cannot be bounceable")
    assert(
        not (def.bounceable == true and (def.noCollider or def.sensor or def.platform or soulIgnored)),
        "bounceable Husk needs a solid collider that blocks Souls"
    )

    Vessel.init(self, vesselDef)

    self.animOpts = def.animOpts
    self.groundEffect = groundEffect
    self.walkableTop = walkableTop
    self.bounceable = def.bounceable ~= false
        and not self.walkableTop
        and not def.sensor
        and def.platform == nil
        and not def.noCollider
        and not soulIgnored
    if def.platform then
        self.platform = {
            width = def.platform.width,
            height = def.platform.height,
            thickness = def.platform.thickness or 4,
            surfaceOnly = def.platform.surfaceOnly ~= false,
        }
    end
end

---Create a new Husk.
---@param def HuskDef
---@return Husk
function Husk.new(def)
    return Vessel.new(def, Husk)
end

return Husk
