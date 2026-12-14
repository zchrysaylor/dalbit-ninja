local Vessel = require("src.vessel.Vessel")

---@class HuskPlatformDef
---@field width number Walkable deck width in ground-plane pixels.
---@field height number Walkable deck height in ground-plane pixels.
---@field thickness? number Deck underside thickness in pixels (defaults to 4).
---@field surfaceOnly? boolean When true (default), actors walking underneath do not snap up onto the deck.

---@class HuskDef : VesselDef
---@field animOpts? {frames: string, row: integer, interval: number, paused?: boolean} Optional animation config.
---@field platform? HuskPlatformDef Optional surface-only platform deck descriptor (e.g. bridges).

---Static or lightly animated world object (Challacade's "Prop").
---Concrete (`Husk.new`) and subclassable (`Projectile`).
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
    vesselDef.tags = def.tags or { "husk" }
    Vessel.init(self, vesselDef)

    self.animOpts = def.animOpts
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
