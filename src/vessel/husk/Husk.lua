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
---@field colliderTag? ColliderTag Primary Box2D collider tag. Defaults to `"solid"` unless `colliderTags` is given alone.

---Static or lightly animated world object (Challacade's "Prop").
---Concrete (`Husk.new`) and subclassable (`Projectile`).
---`zHeight` defaults to `math.max(1, math.floor(height / 2))` when omitted.
---@class Husk : Vessel
---@field animOpts? {frames: string, row: integer, interval: number, paused?: boolean}
---@field platform? {width: number, height: number, thickness: number, surfaceOnly: boolean}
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
---@param def HuskDef
---@return nil
function Husk:init(def)
    local vesselDef = Util.shallowCopy(def)
    vesselDef.shape = def.shape or "rectangle"
    vesselDef.bodyType = def.bodyType or "static"
    -- An explicit `colliderTags` list alone replaces the `"solid"` default (e.g. projectiles).
    if def.colliderTags and not def.colliderTag then
        vesselDef.colliderTags = Tag.merge(def.colliderTags)
    else
        vesselDef.colliderTags = Tag.merge({ def.colliderTag or "solid" }, def.colliderTags)
    end
    vesselDef.zHeight = def.zHeight or math.max(1, math.floor(def.height / 2))
    Vessel.init(self, vesselDef)

    self.animOpts = def.animOpts
    self.groundEffect = def.groundEffect == true
    self.walkableTop = def.walkableTop == true
    assert(not (self.walkableTop and (def.noCollider or def.sensor)), "walkableTop Husk needs a solid collider")
    self.bounceable = def.bounceable ~= false
        and not self.walkableTop
        and not def.sensor
        and def.platform == nil
        and not def.noCollider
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
