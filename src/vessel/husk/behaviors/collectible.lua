---Collectible behavior: brief `"ghost"` spawn window, gentle hover bob, magnet pull to the
---player, one-time collection guard, and item delivery via `onCollect` or `behaviorCtx.collectItem`.
---Map-placed pickups with a `uid` persist pickup state in `"chests"`.
---@class HuskCollectibleConfig
---@field itemId? string Item key delivered on pickup. Defaults to `husk.uid` or `"item"`.
---@field count? integer Amount delivered per pickup. Defaults to 1.
---@field ghostDuration? number Seconds the collider stays `"ghost"` after spawn. Defaults to 0.2.
---@field bobSpeed? number Hover bob angular speed. Defaults to 4.
---@field bobAmplitude? number Hover bob amplitude in pixels. Defaults to 1.5.
---@field magnetRadius? number Pull radius in pixels. Defaults to 44.
---@field collectRadius? number Pickup radius in pixels. Defaults to 8.
---@field magnetSpeed? number Pull speed in pixels/sec. Defaults to 160.
---@field persist? boolean Persist one-time pickup by `husk.uid` in `"chests"`. Defaults to true when `uid` is set.
---@field unlock? string|boolean Optional unlock key forwarded to `ctx.collectItem`.
---@field sfx? string Optional audio path played on pickup.
---@field onCollect? fun(husk: Husk, ctx: HuskBehaviorContext, behavior: HuskCollectibleBehavior) Custom pickup hook.

---@class HuskCollectibleBehavior
---@field husk Husk Owning Husk.
---@field config HuskCollectibleConfig Behavior config.
---@field ctx HuskBehaviorContext Runtime callbacks.
---@field ghostTimer number Seconds left in the post-spawn ghost window.
---@field clock number Elapsed seconds driving the hover bob.
---@field collected boolean True once picked up.
---@field afterCollect? fun() Optional post-collection callback (e.g. chest completion).
---@field collect fun(self: HuskCollectibleBehavior): nil
---@field update fun(self: HuskCollectibleBehavior, dt: number): nil
---@field destroy fun(self: HuskCollectibleBehavior): nil

local Collectible = {}

local DEFAULT_GHOST_DURATION = 0.2
local DEFAULT_BOB_SPEED = 4
local DEFAULT_BOB_AMPLITUDE = 1.5
local DEFAULT_MAGNET_RADIUS = 44
local DEFAULT_COLLECT_RADIUS = 8
local DEFAULT_MAGNET_SPEED = 160

---Create a collectible behavior for `husk`.
---@param husk Husk
---@param config HuskCollectibleConfig
---@param ctx HuskBehaviorContext
---@return HuskCollectibleBehavior
function Collectible.new(husk, config, ctx)
    local cfg = config or {}
    local ghostDuration = cfg.ghostDuration
    if ghostDuration == nil then
        ghostDuration = DEFAULT_GHOST_DURATION
    end
    local bobAmplitude = cfg.bobAmplitude
    if bobAmplitude == nil then
        bobAmplitude = DEFAULT_BOB_AMPLITUDE
    end

    local self = {
        husk = husk,
        config = cfg,
        ctx = ctx or {},
        ghostTimer = ghostDuration,
        clock = 0,
        collected = false,
    }

    local bobSpeed = cfg.bobSpeed or DEFAULT_BOB_SPEED
    local magnetRadius = cfg.magnetRadius or DEFAULT_MAGNET_RADIUS
    local collectRadius = cfg.collectRadius or DEFAULT_COLLECT_RADIUS
    local magnetSpeed = cfg.magnetSpeed or DEFAULT_MAGNET_SPEED
    local itemId = cfg.itemId or husk.uid or "item"
    local count = cfg.count or 1
    local persistWorldPickup = husk.uid ~= nil and cfg.persist ~= false
    local baseDrawOffsetY = husk.drawOffsetY

    local ghostAdded = false

    ---Restore the collider tags added by the post-spawn ghost window.
    ---@return nil
    local function restoreGhostTags()
        if ghostAdded and husk.collider and not husk.collider:isDestroyed() then
            husk.collider:removeTags("ghost")
        end
        ghostAdded = false
    end

    ---Collect this item once, delivering the pickup and removing the Husk.
    ---@return nil
    function self:collect()
        if self.collected then
            return
        end
        self.collected = true
        restoreGhostTags()
        if cfg.sfx then
            Audio.play(cfg.sfx)
        end
        if persistWorldPickup and husk.uid then
            Save.setState("chests", husk.uid, true)
        end
        if cfg.onCollect then
            cfg.onCollect(self.husk, self.ctx, self)
        elseif self.ctx.collectItem then
            self.ctx.collectItem(self.husk, itemId, count, cfg.unlock)
        end
        if self.afterCollect then
            self.afterCollect()
        end
        self.husk:markForRemoval()
    end

    ---Advance the ghost window, hover bob, magnet pull, and pickup check.
    ---@param dt number Delta time in seconds.
    ---@return nil
    function self:update(dt)
        if self.ghostTimer > 0 then
            self.ghostTimer = math.max(0, self.ghostTimer - dt)
            if self.ghostTimer <= 0 then
                restoreGhostTags()
            end
        end

        self.clock = self.clock + dt
        husk.drawOffsetY = baseDrawOffsetY + math.sin(self.clock * bobSpeed) * bobAmplitude

        if self.collected or self.ghostTimer > 0 or husk:isRemoved() then
            return
        end
        if husk.collider and husk.collider:isDestroyed() then
            return
        end

        local getPlayer = self.ctx.getPlayer
        local player = getPlayer and getPlayer()
        if not player or player:isRemoved() or (player.isDead and player:isDead()) then
            return
        end
        if not Height.vesselsOverlapZ(husk, player) then
            return
        end

        local hx, hy = husk:getPosition()
        local px, py = player:getPosition()
        local dx, dy = px - hx, py - hy
        local dist = math.sqrt(dx * dx + dy * dy)
        if dist <= collectRadius then
            self:collect()
            return
        end
        if dist <= magnetRadius and dist > 0 then
            local step = math.min(magnetSpeed * dt, dist)
            local nx = hx + (dx / dist) * step
            local ny = hy + (dy / dist) * step
            husk:setPosition(nx, ny)
            husk.x = nx
            husk.y = ny
            if dist - step <= collectRadius then
                self:collect()
            end
        end
    end

    ---Restore ghost tags when destroyed before the ghost window expires.
    ---@return nil
    function self:destroy()
        restoreGhostTags()
    end

    if persistWorldPickup and husk.uid and Save.getState("chests", husk.uid) == true then
        self.collected = true
        self.ghostTimer = 0
        husk:markForRemoval()
        ---@cast self HuskCollectibleBehavior
        return self
    end

    if
        husk.collider
        and not husk.collider:isDestroyed()
        and self.ghostTimer > 0
        and not husk.collider:hasTag("ghost")
    then
        husk.collider:addTags("ghost")
        ghostAdded = true
    end

    ---@cast self HuskCollectibleBehavior
    return self
end

return Collectible
