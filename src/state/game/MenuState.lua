local BaseState = require("src.state.BaseState")

local VOLUME_STEPS = 10
local ON_OFF = { "Off", "On" }
-- Wide enough for the capture prompt and every binding label, so the panel keeps its size while rebinding.
local BINDING_PAGE_WIDTH = 136

---@type table<InputDevice, string>
local CAPTURE_PROMPTS = { kbm = "Press key...", gamepad = "Press button..." }

---Binding row waiting for the player's next input.
---@class MenuBindingCapture
---@field action InputAction
---@field device InputDevice

---Game menu overlay: resume, settings, controls, new game, and quit. Opened with `KEY_MENU`.
---Defines the menu pages and interactive rebinding; layout, widgets, and interaction live in `MenuView`.
---Pages never scroll: rows (with their 3px gaps) must total at most 103 UI pixels.
---@class MenuState : BaseState
---@field inputContext InputContext
---@field title string Main page title.
---@field closeLabel string Label of the button that closes the menu.
---@field onNewGame? fun() Erases the save and starts over; adds "New Game" to the main page.
---@field newGameTitle? string Opens directly on the New Game confirmation with this title.
---@field capturing? MenuBindingCapture
---@field menu MenuView
local MenuState = {}
MenuState.__index = MenuState
setmetatable(MenuState, { __index = BaseState })

---@type string
MenuState.STATE_NAME = "menu"

---Build a button that opens another page.
---@param label string
---@param buildPage fun(): MenuPage
---@return MenuButton
local function pageButton(label, buildPage)
    return {
        kind = "button",
        label = label,
        onSelect = function(menu)
            menu:openPage(buildPage())
        end,
    }
end

---Build a button that returns to the previous page, closing the menu from the first page.
---@param label? string Defaults to "Back".
---@return MenuButton
local function backButton(label)
    return {
        kind = "button",
        label = label or "Back",
        onSelect = function(menu)
            menu:back()
        end,
    }
end

---Build a volume slider for an audio bus.
---@param label string
---@param bus AudioBus
---@return MenuSlider
local function volumeSlider(label, bus)
    return {
        kind = "slider",
        label = label,
        steps = VOLUME_STEPS,
        get = function()
            return math.floor(Settings.values.volumes[bus] * VOLUME_STEPS + 0.5)
        end,
        set = function(step)
            Settings.setVolume(bus, step / VOLUME_STEPS)
        end,
    }
end

---Build an Off/On choice.
---@param label string
---@param get fun(): boolean
---@param set fun(on: boolean)
---@return MenuChoice
local function toggle(label, get, set)
    return {
        kind = "choice",
        label = label,
        options = ON_OFF,
        get = function()
            return get() and 2 or 1
        end,
        set = function(index)
            set(index == 2)
        end,
    }
end

---Build the root pause/title menu page.
---@return MenuPage
function MenuState:buildMainPage()
    ---@type MenuItem[]
    local items = {
        {
            kind = "button",
            label = self.closeLabel,
            onSelect = function(menu)
                menu:close()
            end,
        },
        pageButton("Settings", function()
            return self:buildSettingsPage()
        end),
        pageButton("Controls", function()
            return self:buildControlsPage()
        end),
    }
    if self.onNewGame then
        table.insert(
            items,
            pageButton("New Game", function()
                return self:buildNewGamePage()
            end)
        )
    end
    table.insert(items, {
        kind = "button",
        label = "Quit Game",
        onSelect = function()
            love.event.quit()
        end,
    })

    return { title = self.title, width = 88, items = items }
end

---Build the confirmation page shown before the current save is erased.
---@return MenuPage
function MenuState:buildNewGamePage()
    return {
        title = self.newGameTitle or "New Game",
        width = 112,
        -- start on Cancel so a held or repeated confirm press cannot erase the save
        initialFocus = 3,
        items = {
            { kind = "info", label = "Erase current save?", value = "" },
            {
                kind = "button",
                label = "Erase and Start",
                onSelect = function()
                    self.onNewGame()
                end,
            },
            backButton("Cancel"),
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
            volumeSlider("Volume", "master"),
            pageButton("Audio Mix", function()
                return self:buildAudioMixPage()
            end),
            pageButton("Display", function()
                return self:buildDisplayPage()
            end),
            backButton(),
        },
    }
end

---Build the per-bus volume page.
---@return MenuPage
function MenuState:buildAudioMixPage()
    return {
        title = "Audio Mix",
        width = 148,
        items = {
            volumeSlider("Effects", "sfx"),
            volumeSlider("Music", "music"),
            volumeSlider("Ambience", "ambience"),
            volumeSlider("Interface", "ui"),
            backButton(),
        },
    }
end

---Build the display options page.
---@return MenuPage
function MenuState:buildDisplayPage()
    return {
        title = "Display",
        width = 148,
        items = {
            toggle("Fullscreen", function()
                return Settings.values.fullscreen
            end, Settings.setFullscreen),
            toggle("VSync", function()
                return Settings.values.vsync
            end, Settings.setVsync),
            toggle("Show FPS", function()
                return Settings.values.showFps
            end, Settings.setShowFps),
            backButton(),
        },
    }
end

---Build the controls overview page.
---@return MenuPage
function MenuState:buildControlsPage()
    return {
        title = "Controls",
        width = 120,
        items = {
            {
                kind = "info",
                label = "Flip",
                value = function()
                    return "Press " .. Input.getPromptLabel(Input.ACTION.JUMP) .. " in air"
                end,
            },
            pageButton("Movement", function()
                return self:buildMovementPage()
            end),
            pageButton("Actions", function()
                return self:buildActionsPage()
            end),
            {
                kind = "button",
                label = "Reset Defaults",
                onSelect = function()
                    Settings.resetBindings()
                end,
            },
            backButton(),
        },
    }
end

---Build the movement bindings page.
---@return MenuPage
function MenuState:buildMovementPage()
    return {
        title = "Movement",
        width = BINDING_PAGE_WIDTH,
        items = {
            self:bindingRow("Up", Input.ACTION.MOVE_UP),
            self:bindingRow("Down", Input.ACTION.MOVE_DOWN),
            self:bindingRow("Left", Input.ACTION.MOVE_LEFT),
            self:bindingRow("Right", Input.ACTION.MOVE_RIGHT),
            backButton(),
        },
    }
end

---Build the action bindings page.
---@return MenuPage
function MenuState:buildActionsPage()
    return {
        title = "Actions",
        width = BINDING_PAGE_WIDTH,
        items = {
            self:bindingRow("Jump", Input.ACTION.JUMP),
            self:bindingRow("Attack", Input.ACTION.PRIMARY_ATTACK),
            self:bindingRow("Throw", Input.ACTION.SECONDARY_ATTACK),
            self:bindingRow("Interact", Input.ACTION.INTERACT),
            self:bindingRow("Guide", Input.ACTION.DIRECTORY),
            self:bindingRow("Brake", Input.ACTION.HANDBRAKE),
            backButton(),
        },
    }
end

---Build a row showing an action's control on the active device; selecting it rebinds the action.
---@param label string
---@param action InputAction
---@return MenuBinding
function MenuState:bindingRow(label, action)
    return {
        kind = "binding",
        label = label,
        value = function()
            local capturing = self.capturing
            if capturing and capturing.action == action then
                return CAPTURE_PROMPTS[capturing.device]
            end
            return Input.getPromptLabel(action)
        end,
        onSelect = function()
            self:beginRebind(action)
        end,
    }
end

---Bind the active device's next input to `action`. Escape or Start keeps the current binding.
---@param action InputAction
---@return nil
function MenuState:beginRebind(action)
    local device = Input.activeDevice
    self.capturing = { action = action, device = device }
    Input.beginCapture(device, function(binding)
        self.capturing = nil
        -- mouse movement during the capture must not move focus afterwards
        self.menu:syncMousePosition()
        if binding then
            Settings.rebind(device, action, binding)
        end
    end)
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
    local opensNewGame = self.onNewGame and self.newGameTitle
    self.menu:openPage(opensNewGame and self:buildNewGamePage() or self:buildMainPage())
    -- the mouse only takes focus once it moves, so keyboard focus starts on the first button
    self.menu:syncMousePosition()
end

---Cancel any rebind in progress and store changed settings.
---@return nil
function MenuState:exitState()
    Input.cancelCapture()
    Settings.save()
end

---Forward UI input actions to the menu view.
---@param action InputAction
---@param phase InputPhase
---@return nil
function MenuState:handleInput(action, phase)
    self.menu:handleInput(action, phase)
end

---Update menu pointer hover, drag, and held-click recovery. Focus stays put while capturing a binding.
---@param dt number Delta time in seconds
---@return nil
function MenuState:update(dt)
    if not self.capturing then
        self.menu:update(dt)
    end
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

---@class MenuStateOpts
---@field title? string Main page title (defaults to "Paused").
---@field closeLabel? string Label of the button that closes the menu (defaults to "Resume").
---@field onNewGame? fun() Erases the save and starts over; adds "New Game" to the main page.
---@field newGameTitle? string With `onNewGame`, opens directly on the New Game confirmation with this title.

---Create a new MenuState.
---@param opts? MenuStateOpts
---@return MenuState
function MenuState.new(opts)
    opts = opts or {}
    local self = BaseState.new(MenuState)
    self.stateName = MenuState.STATE_NAME
    self.inputContext = Input.CONTEXT.UI
    self.title = opts.title or "Paused"
    self.closeLabel = opts.closeLabel or "Resume"
    self.onNewGame = opts.onNewGame
    self.newGameTitle = opts.newGameTitle
    return self
end

return MenuState
