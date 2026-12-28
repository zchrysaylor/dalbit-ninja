---Checkpoint behavior: proximity hysteresis (save/exit radii + height overlap) or manual interact.
---@class HuskCheckpointConfig
---@field saveRadius? number Enter radius in pixels. Defaults to 24.
---@field saveResetRadius? number Exit radius in pixels for hysteresis. Defaults to 36.
---@field interact? boolean When true, behaves as a manual interactable instead of proximity.

---@class HuskCheckpointBehavior
---@field husk Husk Owning Husk.
---@field config HuskCheckpointConfig Behavior config.
---@field ctx HuskBehaviorContext Runtime callbacks.
---@field manual boolean Whether this checkpoint uses manual interaction.
---@field inside boolean Hysteresis latch for the player being inside `saveRadius`.
---@field canInteract fun(self: HuskCheckpointBehavior, interactor?: Vessel): boolean
---@field interact fun(self: HuskCheckpointBehavior, interactor?: Vessel): nil
---@field update fun(self: HuskCheckpointBehavior, dt: number): nil

local Checkpoint = {}

local DEFAULT_SAVE_RADIUS = 24
local DEFAULT_SAVE_RESET_RADIUS = 36

---Create a checkpoint behavior for `husk`.
---@param husk Husk
---@param config HuskCheckpointConfig
---@param ctx HuskBehaviorContext
---@return HuskCheckpointBehavior
function Checkpoint.new(husk, config, ctx)
    local cfg = config or {}
    local self = {
        husk = husk,
        config = cfg,
        ctx = ctx or {},
        manual = cfg.interact == true,
        inside = false,
    }

    local saveRadius = cfg.saveRadius or DEFAULT_SAVE_RADIUS
    local saveResetRadius = math.max(saveRadius, cfg.saveResetRadius or DEFAULT_SAVE_RESET_RADIUS)

    ---Notify the realm or broadcast the checkpoint reach event.
    ---@return nil
    local function reach()
        if self.ctx.reachCheckpoint then
            self.ctx.reachCheckpoint(self.husk)
        else
            Herald.decree(Events.REALM_CHECKPOINT_REACHED, self.husk)
        end
    end

    ---Return whether this checkpoint accepts manual interaction.
    ---@param _interactor? Vessel
    ---@return boolean
    function self:canInteract(_interactor)
        return self.manual and not self.husk:isRemoved()
    end

    ---Manually trigger the checkpoint.
    ---@param interactor? Vessel
    ---@return nil
    function self:interact(interactor)
        if not self:canInteract(interactor) then
            return
        end
        reach()
    end

    ---Advance proximity checkpoint detection with hysteresis.
    ---Height overlap is required on entry only so jumping beside a shrine never re-fires saves.
    ---@param _dt number Delta time in seconds.
    ---@return nil
    function self:update(_dt)
        if self.manual then
            return
        end
        local getPlayer = self.ctx.getPlayer
        local player = getPlayer and getPlayer()
        if not player or player:isRemoved() or (player.isDead and player:isDead()) then
            self.inside = false
            return
        end

        local hx, hy = self.husk:getPosition()
        local px, py = player:getPosition()
        local distSq = Util.distanceSquared(hx, hy, px, py)
        if self.inside then
            if distSq >= saveResetRadius * saveResetRadius then
                self.inside = false
            end
        elseif distSq <= saveRadius * saveRadius and Height.vesselsOverlapZ(self.husk, player) then
            self.inside = true
            reach()
        end
    end

    ---@cast self HuskCheckpointBehavior
    return self
end

return Checkpoint
