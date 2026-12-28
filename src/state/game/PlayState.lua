local BaseState = require("src.state.BaseState")

---Main gameplay state.
---@class PlayState : BaseState
---@field inputContext InputContext
---@field realm Realm The active world/level controller
---@field heraldGroup HeraldMuster?
---@field autosave boolean Whether entering an outdoor map commits a checkpoint.
---@field needsCheckpoint boolean Whether play starts somewhere other than the saved checkpoint.
local PlayState = {}
PlayState.__index = PlayState
setmetatable(PlayState, { __index = BaseState })

---@type string
PlayState.STATE_NAME = "play"

local START_MAP = "map-start"

---Return the saved weapon for each attack slot, keeping the current one where the saved name is unknown.
---@param slots table<InputAction, string> Currently equipped slots.
---@param saved table
---@return table<InputAction, string>
local function restoreSlots(slots, saved)
    local restored = {}
    for slot, weaponName in pairs(slots) do
        local savedName = saved[slot]
        local isKnown = WeaponRegistry.melee[savedName] or WeaponRegistry.ranged[savedName]
        restored[slot] = isKnown and savedName or weaponName
    end
    return restored
end

---Restore the player, Hanok, and map from a save.
---Uses the start map when the save has no usable checkpoint map, and the default spawn when the
---checkpoint is outside its map.
---@param data SaveData
---@return nil
function PlayState:resume(data)
    local realm, checkpoint = self.realm, data.checkpoint
    local hanok = Util.shallowCopy(data.hanok or {})
    if checkpoint and not MapData.exists(checkpoint.map) then
        checkpoint = nil
        hanok.berth = nil -- dock at the start map too, so the player is not stranded without the ship
    end

    realm.hanok:restore(hanok) -- before the map loads, which places the ship at its berth
    local inventory = realm.player.inventory
    inventory.slots = restoreSlots(inventory.slots, data.player.slots)

    local map = MapData.load(checkpoint and checkpoint.map or START_MAP)
    if checkpoint then
        local x, y = checkpoint.x, checkpoint.y
        local mapW, mapH = map:getPixelDimensions()
        -- the map may have shrunk since the save
        if x > 0 and x < mapW and y > 0 and y < mapH then
            realm:enterMap(map, x, y, checkpoint.apex)
            self.needsCheckpoint = false
            return
        end
    end
    realm:enterMap(map)
end

---Commit the player's position, equipment, and ship to the active save.
---Does nothing inside the Hanok, so its last outdoor checkpoint stands.
---@return nil
function PlayState:saveCheckpoint()
    local realm = self.realm
    if realm.hanok:isInterior() then
        return
    end

    local player = realm.player
    Save.commit({
        checkpoint = {
            map = realm.mapData.name,
            x = player.x,
            y = player.y,
            apex = Height.fromPixels(player.elevation),
        },
        player = { slots = Util.shallowCopy(player.inventory.slots) },
        hanok = realm.hanok:snapshot(),
    })
end

---Called when this state becomes active.
---@param opts? table Optional options.
---@return nil
function PlayState:enterState(opts)
    self.heraldGroup = Herald.muster()

    self.heraldGroup:hearken(Events.REALM_WARP_TRIGGERED, function(warp)
        UnsavedMapState.guard(self.realm, function()
            Transition.fade(FADE_RATE, function()
                self.realm:loadWarp(warp)
            end)
        end)
    end)

    if not self.autosave then
        return
    end

    local function markVisited(mapData)
        if mapData and not mapData.properties.hanok then
            Save.setState("visited", mapData.name, true)
        end
    end

    self.heraldGroup:hearken(Events.REALM_MAP_ENTERED, function(mapData, player)
        if player == self.realm.player then
            markVisited(mapData)
            self:saveCheckpoint()
        end
    end)

    self.heraldGroup:hearken(Events.REALM_CHECKPOINT_REACHED, function(source)
        if Save.data == nil then
            return
        end
        if source and source.collider and not source.collider:isDestroyed() then
            if source.collider.body:getWorld() ~= self.realm.world then
                return
            end
        end
        self:saveCheckpoint()
    end)

    markVisited(self.realm.mapData)
    if self.needsCheckpoint then
        self:saveCheckpoint() -- the first map loaded before this subscription
    end
end

---Called when this state is deactivated.
---@return nil
function PlayState:exitState()
    if self.heraldGroup then
        self.heraldGroup:unhearkenAll()
        self.heraldGroup = nil
    end

    self.realm:destroy()
end

---Route gameplay input actions to the menu or active player.
---Only `PRIMARY_ATTACK` and `SECONDARY_ATTACK` act on release (ranged fires on release);
---every other action is press-only.
---@param action InputAction
---@param phase InputPhase
---@return nil
function PlayState:handleInput(action, phase)
    local isAttack = action == Input.ACTION.PRIMARY_ATTACK or action == Input.ACTION.SECONDARY_ATTACK

    if phase == Input.PHASE.RELEASED and not isAttack then
        return
    end

    if action == Input.ACTION.TOGGLE_MENU then
        GStateStack:push(MenuState.new())
        return
    end

    if self.realm.cutscene:isActive() then
        return
    end

    if Transition.isActive then
        return
    end

    local hanok = self.realm.hanok
    if action == Input.ACTION.TOGGLE_EDITOR and DEV_MODE and self.realm.mapData and not hanok:isInterior() then
        GStateStack:push(EditorState.new(self.realm))
        return
    end

    if hanok:handleInput(self.realm, action, phase) then
        return
    end

    local player = self.realm.player
    if action == Input.ACTION.INTERACT then
        if self.realm.interactTarget then
            player:interact(self.realm.interactTarget)
        end
    elseif action == Input.ACTION.JUMP then
        player:jump()
    elseif isAttack then
        if phase == Input.PHASE.RELEASED then
            player:releaseWeaponSlot(action)
        else
            player:pressWeaponSlot(action)
        end
    end
end

---Advance the active realm while no transition is playing.
---@param dt number Delta time in seconds
---@return nil
function PlayState:update(dt)
    if not Transition.isActive then
        self.realm:update(dt)
    end
end

---Render the active realm and transition overlay.
---@return nil
function PlayState:draw()
    self.realm:draw()
    if GStateStack:isTop(PlayState.STATE_NAME) then
        self.realm.hanok:drawHud(self.realm)
        self.realm:drawHudPrompt()
    end
    Transition.draw() -- must be drawn after realm's draw to take effect
end

---@class PlayStateOpts
---@field save? boolean Resume the active save and commit checkpoints to it. Off by default.

---Create a new PlayState.
---@param opts? PlayStateOpts
---@return PlayState
function PlayState.new(opts)
    local self = BaseState.new(PlayState)
    self.stateName = PlayState.STATE_NAME
    self.inputContext = Input.CONTEXT.GAMEPLAY

    self.autosave = opts ~= nil and opts.save == true
    self.needsCheckpoint = true

    if not self.autosave and Save.data == nil then
        Triggers.resetEphemeral()
    end

    self.realm = Realm.new()
    self.realm:setDialogueOpener(function(dialogueOpts)
        self.realm.player:cancelAim()
        local wrapped = Util.shallowCopy(dialogueOpts or {})
        local onClose = dialogueOpts and dialogueOpts.onClose
        wrapped.onClose = function()
            local player = self.realm.player
            player:cancelAim()
            player.buffer = {}
            player.timers:start("grace", 0.35)
            if onClose then
                onClose()
            end
        end
        GStateStack:push(DialogueState.new(wrapped))
    end)
    if self.autosave and Save.data then
        self:resume(Save.data)
    else
        self.realm:loadMap(START_MAP)
    end

    return self
end

return PlayState
