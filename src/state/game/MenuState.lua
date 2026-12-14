local BaseState = require("src.state.BaseState")

local VOLUME_STEPS = 10
local ON_OFF = { "Off", "On" }

local KEY_LABELS = {
    escape = "Esc",
    lgui = "Cmd",
    rgui = "Cmd",
    ["return"] = "Enter",
    space = "Space",
}

---Game menu overlay: resume, settings, controls, and quit. Opened with `KEY_MENU`.
---Defines the pause/settings/controls pages; layout, widgets, and interaction live in `MenuView`.
---@class MenuState : BaseState
---@field inputContext InputContext
---@field title string Main page title.
---@field closeLabel string Label of the button that closes the menu.
---@field menu MenuView
local MenuState = {}
MenuState.__index = MenuState
setmetatable(MenuState, { __index = BaseState })

---@type string
MenuState.STATE_NAME = "menu"

---Readable name for a LOVE key constant.
---@param key string
---@return string
local function keyLabel(key)
    return KEY_LABELS[key] or key:upper()
end

---Convert a boolean to an On/Off choice index (1 = Off, 2 = On).
---@param isOn boolean
---@return integer
local function boolToIndex(isOn)
    return isOn and 2 or 1
end

---Build the root pause/title menu page.
---@return MenuPage
function MenuState:buildMainPage()
    return {
        title = self.title,
        width = 88,
        items = {
            {
                kind = "button",
                label = self.closeLabel,
                onSelect = function(menu)
                    menu:close()
                end,
            },
            {
                kind = "button",
                label = "Settings",
                onSelect = function(menu)
                    menu:openPage(self:buildSettingsPage())
                end,
            },
            {
                kind = "button",
                label = "Controls",
                onSelect = function(menu)
                    menu:openPage(self:buildControlsPage())
                end,
            },
            {
                kind = "button",
                label = "Quit Game",
                onSelect = function()
                    love.event.quit()
                end,
            },
        },
    }
end

---Build the settings menu page.
---@return MenuPage
function MenuState:buildSettingsPage()
    return {
        title = "Settings",
        width = 148,
        items = {
            {
                kind = "slider",
                label = "Volume",
                steps = VOLUME_STEPS,
                get = function()
                    return math.floor(love.audio.getVolume() * VOLUME_STEPS + 0.5)
                end,
                set = function(step)
                    love.audio.setVolume(step / VOLUME_STEPS)
                end,
            },
            {
                kind = "choice",
                label = "Fullscreen",
                options = ON_OFF,
                get = function()
                    return boolToIndex(love.window.getFullscreen())
                end,
                set = function(index)
                    love.window.setFullscreen(index == 2, "desktop")
                    Lens.setZoom(View.getScale())
                end,
            },
            {
                kind = "choice",
                label = "VSync",
                options = ON_OFF,
                get = function()
                    return boolToIndex(love.window.getVSync() ~= 0)
                end,
                set = function(index)
                    love.window.setVSync(index == 2 and 1 or 0)
                end,
            },
            {
                kind = "choice",
                label = "Show FPS",
                options = ON_OFF,
                get = function()
                    return boolToIndex(Debug.showFPS)
                end,
                set = function(index)
                    Debug.showFPS = index == 2
                end,
            },
            {
                kind = "button",
                label = "Back",
                onSelect = function(menu)
                    menu:back()
                end,
            },
        },
    }
end

---Build the controls reference page.
---@return MenuPage
function MenuState:buildControlsPage()
    local move = keyLabel(KEY_UP) .. keyLabel(KEY_LEFT) .. keyLabel(KEY_DOWN) .. keyLabel(KEY_RIGHT)

    return {
        title = "Controls",
        width = 120,
        items = {
            { kind = "info", label = "Move", value = move },
            { kind = "info", label = "Jump", value = keyLabel(KEY_JUMP) },
            { kind = "info", label = "Flip", value = keyLabel(KEY_JUMP) .. " again in air" },
            { kind = "info", label = "Attack / Throw", value = "Click / " .. keyLabel(KEY_SECONDARY_ATTACK) },
            {
                kind = "info",
                label = "Guide / Brake",
                value = keyLabel(KEY_DIRECTORY) .. " / " .. keyLabel(KEY_HANDBRAKE),
            },
            { kind = "info", label = "Interact / Menu", value = keyLabel(KEY_INTERACT) .. " / " .. keyLabel(KEY_MENU) },
            {
                kind = "button",
                label = "Back",
                onSelect = function(menu)
                    menu:back()
                end,
            },
        },
    }
end

---Remove the menu, returning to the state beneath it.
---@return nil
function MenuState:close()
    if GStateStack:isTop(self.stateName) then
        GStateStack:pop()
    end
end

---Called when this state becomes active.
---@param opts? table Optional options.
---@return nil
function MenuState:enterState(opts)
    self.menu = MenuView.new({
        onClose = function()
            self:close()
        end,
    })
    self.menu:openPage(self:buildMainPage())
    -- the mouse only takes focus once it moves, so keyboard focus starts on the first button
    self.menu:syncMousePosition()
end

---Forward UI input actions to the menu view.
---@param action InputAction
---@param phase InputPhase
---@return nil
function MenuState:handleInput(action, phase)
    self.menu:handleInput(action, phase)
end

---Update menu pointer hover, drag, and held-click recovery.
---@param dt number Delta time in seconds
---@return nil
function MenuState:update(dt)
    self.menu:update(dt)
end

---Render the active menu page.
---@return nil
function MenuState:draw()
    self.menu:draw()
end

---Return the active menu page entry, or nil if none.
---@return MenuPageEntry?
function MenuState:currentEntry()
    return self.menu:currentEntry()
end

---Return the currently focused menu item, or nil if none.
---@return MenuItem?
function MenuState:focusedItem()
    return self.menu:focusedItem()
end

---Return the screen-pixel center of the current page's item with this label, for dev scenarios.
---@param label string
---@return number? x
---@return number? y
function MenuState:getItemScreenCenter(label)
    return self.menu:getItemScreenCenter(label)
end

---Create a new MenuState.
---@param opts? { title?: string, closeLabel?: string }
---@return MenuState
function MenuState.new(opts)
    opts = opts or {}
    local self = BaseState.new(MenuState)
    self.stateName = MenuState.STATE_NAME
    self.inputContext = Input.CONTEXT.UI
    self.title = opts.title or "Paused"
    self.closeLabel = opts.closeLabel or "Resume"
    return self
end

return MenuState
