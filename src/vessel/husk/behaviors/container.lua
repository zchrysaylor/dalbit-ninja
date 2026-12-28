---Container behavior: opens once, swaps to an open sprite, persists in `Save` `"chests"`,
---and emits cargo through `behaviorCtx.spawnHusk` without duplicating loot after reload.
---@class HuskContainerConfig
---@field openSpriteKey? string Sprite key in `GArt` swapped in once opened.
---@field cargo? string|HuskCargoEntry|HuskCargoEntry[] Cargo husk IDs spawned on opening.
---@field reusable? boolean When true the container stays interactable after opening.

---@class HuskContainerBehavior
---@field husk Husk Owning Husk.
---@field config HuskContainerConfig Behavior config.
---@field ctx HuskBehaviorContext Runtime callbacks.
---@field opened boolean Whether this container has been opened (persisted).
---@field looted boolean Whether cargo has already been emitted/discarded.
---@field canInteract fun(self: HuskContainerBehavior, interactor?: Vessel): boolean
---@field interact fun(self: HuskContainerBehavior, interactor?: Vessel): nil

local Container = {}

---Create a container behavior for `husk`.
---@param husk Husk
---@param config HuskContainerConfig
---@param ctx HuskBehaviorContext
---@return HuskContainerBehavior
function Container.new(husk, config, ctx)
    local cfg = config or {}
    local self = {
        husk = husk,
        config = cfg,
        ctx = ctx or {},
        opened = false,
        looted = false,
    }

    if husk.uid then
        self.opened = Save.getState("chests", husk.uid) == true
    end
    if self.opened then
        self.looted = true
        if cfg.openSpriteKey then
            husk.spriteSheet =
                assert(GArt[cfg.openSpriteKey], "Missing container sprite in GArt: " .. cfg.openSpriteKey)
        end
    end
    husk.opened = self.opened

    ---Return whether this container can be opened right now.
    ---@param _interactor? Vessel
    ---@return boolean
    function self:canInteract(_interactor)
        if self.husk:isRemoved() then
            return false
        end
        return cfg.reusable == true or not self.opened
    end

    ---Open the container, swap its sprite, and emit non-transient cargo once.
    ---When cargo spawns collectible items, persistent `"chests"` completion waits until those items are
    ---collected so leaving the map early cannot permanently lose uncollected loot.
    ---@param interactor? Vessel
    ---@return nil
    function self:interact(interactor)
        if not self:canInteract(interactor) then
            return
        end
        self.opened = true
        self.husk.opened = true
        if cfg.openSpriteKey then
            self.husk.spriteSheet =
                assert(GArt[cfg.openSpriteKey], "Missing container sprite in GArt: " .. cfg.openSpriteKey)
        end

        local pendingCollectibles = 0
        if not self.looted then
            self.looted = true
            local spawned = self.husk:emitCargo(cfg.cargo, { transient = false }, self.ctx)
            if self.husk.uid then
                for i = 1, #spawned do
                    local drop = spawned[i]
                    if drop.collectible then
                        pendingCollectibles = pendingCollectibles + 1
                        local prevAfter = drop.collectible.afterCollect
                        drop.collectible.afterCollect = function()
                            if prevAfter then
                                prevAfter()
                            end
                            pendingCollectibles = pendingCollectibles - 1
                            if pendingCollectibles <= 0 and self.husk.uid then
                                Save.setState("chests", self.husk.uid, true)
                            end
                        end
                    end
                end
            end
        end

        if self.husk.uid and pendingCollectibles == 0 then
            Save.setState("chests", self.husk.uid, true)
        end
    end

    ---@cast self HuskContainerBehavior
    return self
end

return Container
