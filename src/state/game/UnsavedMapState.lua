local BaseState = require("src.state.BaseState")

---Dev-only prompt shown before a map change that would discard unsaved editor edits.
---@class UnsavedMapState : MenuState
---@field realm Realm Realm holding the edited map.
---@field onLeave fun() Performs the map change once the edits are saved or discarded.
local UnsavedMapState = {}
UnsavedMapState.__index = UnsavedMapState
setmetatable(UnsavedMapState, { __index = MenuState })

---@type string
UnsavedMapState.STATE_NAME = "unsaved_map"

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
        title = self.title,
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
                label = self.closeLabel,
                onSelect = function(menu)
                    menu:close()
                end,
            },
        },
    }
    return page
end

---Create a new UnsavedMapState.
---@param realm Realm
---@param onLeave fun()
---@return UnsavedMapState
function UnsavedMapState.new(realm, onLeave)
    local self = BaseState.new(UnsavedMapState)
    self.stateName = UnsavedMapState.STATE_NAME
    self.inputContext = Input.CONTEXT.UI
    self.title = "Unsaved Map"
    self.closeLabel = "Cancel"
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
