local BaseState = require("src.state.BaseState")
local hanokView = require("src.ui.views.hanokView")

---Main gameplay state.
---@class PlayState : BaseState
---@field inputContext InputContext
---@field realm Realm The active world/level controller
---@field heraldGroup HeraldMuster?
local PlayState = {}
PlayState.__index = PlayState
setmetatable(PlayState, { __index = BaseState })

---@type string
PlayState.STATE_NAME = "play"

---Called when this state becomes active.
---@param opts? table Optional options.
---@return nil
function PlayState:enterState(opts)
    self.heraldGroup = Herald.muster()

    self.heraldGroup:hearken(Events.REALM_WARP_TRIGGERED, function(warp)
        Transition.fade(FADE_RATE, function()
            self.realm:loadMap(warp.mapName, warp.destX, warp.destY)
        end)
    end)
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
---@param action InputAction
---@param phase InputPhase
---@return nil
function PlayState:handleInput(action, phase)
    local isAttack = action == Input.ACTION.PRIMARY_ATTACK or action == Input.ACTION.SECONDARY_ATTACK

    -- only attacks act on release (ranged fires on release); everything else is press-only
    if phase == Input.PHASE.RELEASED and not isAttack then
        return
    end

    if action == Input.ACTION.TOGGLE_MENU then
        GStateStack:push(MenuState.new())
        return
    end

    if Transition.isActive then
        return
    end

    local hanok = self.realm.hanok
    if action == Input.ACTION.TOGGLE_EDITOR and DEV_MODE and self.realm.mapData and not hanok.area then
        GStateStack:push(EditorState.new(self.realm))
        return
    end

    local player = self.realm.player
    if action == Input.ACTION.INTERACT then
        if not hanok:interact(self.realm) then
            player:interact()
        end
    elseif action == Input.ACTION.HANDBRAKE then
        hanok:useLever(player)
    elseif action == Input.ACTION.DIRECTORY and hanok.area then
        GStateStack:push(HanokState.new(self.realm, "guide"))
    elseif action == Input.ACTION.JUMP then
        player:jump()
    elseif isAttack then
        if phase == Input.PHASE.RELEASED then
            player:releaseWeaponSlot(action)
        elseif action ~= Input.ACTION.PRIMARY_ATTACK or not hanok:useLever(player, Lens.getMouseWorldPosition()) then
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
        hanokView.hud(self.realm)
    end
    Transition.draw() -- must be drawn after realm's draw to take effect
end

---Create a new PlayState
---@return PlayState
function PlayState.new()
    local self = BaseState.new(PlayState)
    self.stateName = PlayState.STATE_NAME
    self.inputContext = Input.CONTEXT.GAMEPLAY

    self.realm = Realm.new()
    self.realm:loadMap("map-start")

    return self
end

return PlayState
