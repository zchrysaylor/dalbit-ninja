local BaseState = require("src.state.BaseState")

---Dev-only prompt shown before a map change that would discard unsaved editor edits.
---Owns a `MenuView` directly instead of inheriting `MenuState`, so closing never triggers `Settings.save()`.
---@class UnsavedMapState : BaseState
---@field inputContext InputContext
---@field realm Realm Realm holding the edited map.
---@field onLeave fun() Performs the map change once the edits are saved or discarded.
---@field menu MenuView
local UnsavedMapState = {}
UnsavedMapState.__index = UnsavedMapState
setmetatable(UnsavedMapState, { __index = BaseState })

---@type string
UnsavedMapState.STATE_NAME = "unsaved_map"

---Remove the prompt, returning to the state beneath it.
---@return nil
function UnsavedMapState:close()
    if GStateStack:isTop(self.stateName) then
        GStateStack:pop()
    end
end

---Close the prompt and perform the pending map change.
---@return nil
function UnsavedMapState:leave()
    self:close()
    self.onLeave()
end

---Build the Save / Discard / Cancel page. A failed save keeps the prompt open.
---@return MenuPage
function UnsavedMapState:buildMainPage()
    ---@type MenuPage
    local page
    page = {
        title = "Unsaved Map",
        width = 104,
        items = {
            { kind = "info", label = "Map", value = self.realm.mapData.name },
            {
                kind = "button",
                label = "Save",
                onSelect = function()
                    if self.realm:saveMap() then
                        self:leave()
                    else
                        page.title = "Save Failed"
                    end
                end,
            },
            {
                kind = "button",
                label = "Discard",
                onSelect = function()
                    self:leave()
                end,
            },
            {
                kind = "button",
                label = "Cancel",
                onSelect = function(menu)
                    menu:close()
                end,
            },
        },
    }
    return page
end

---Open the prompt's menu view on entry.
---@param opts? table Optional options.
---@return nil
function UnsavedMapState:enterState(opts)
    self.menu = MenuView.new({
        onClose = function()
            self:close()
        end,
    })
    self.menu:openPage(self:buildMainPage())
    self.menu:syncMousePosition()
end

---Forward UI input actions to the menu view.
---@param action InputAction
---@param phase InputPhase
---@return nil
function UnsavedMapState:handleInput(action, phase)
    self.menu:handleInput(action, phase)
end

---Update menu pointer hover, drag, and held-click recovery.
---@param dt number Delta time in seconds
---@return nil
function UnsavedMapState:update(dt)
    self.menu:update(dt)
end

---Render the dimmed backdrop and prompt menu page.
---@return nil
function UnsavedMapState:draw()
    self.menu:draw()
end

---Create a new UnsavedMapState.
---@param realm Realm
---@param onLeave fun()
---@return UnsavedMapState
function UnsavedMapState.new(realm, onLeave)
    local self = BaseState.new(UnsavedMapState)
    self.stateName = UnsavedMapState.STATE_NAME
    self.inputContext = Input.CONTEXT.UI
    self.realm = realm
    self.onLeave = onLeave
    return self
end

---Run `onLeave` immediately, or prompt first when it would discard unsaved editor edits.
---Requests made while the prompt is already open are ignored.
---@param realm Realm
---@param onLeave fun() Performs the map change.
---@return nil
function UnsavedMapState.guard(realm, onLeave)
    if not DEV_MODE or not realm:isMapDirty() then
        onLeave()
    elseif not GStateStack:isTop(UnsavedMapState.STATE_NAME) then
        GStateStack:push(UnsavedMapState.new(realm, onLeave))
    end
end

return UnsavedMapState
