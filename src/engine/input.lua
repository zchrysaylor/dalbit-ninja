---Keyboard and mouse input manager.
---Resolves physical keys/buttons through the top state's input context and dispatches actions
---directly to `GStateStack:handleInput(action, phase)`.

local QUIT_COMMAND = ":q"

---@class input
---@field commandBuffer string Recently typed text for global command sequences.
local input = {}
input.commandBuffer = ""

---Input contexts determine how physical keys and mouse buttons map to actions.
---@enum InputContext
input.CONTEXT = {
    GAMEPLAY = "gameplay",
    UI = "ui",
    EDITOR = "editor",
}

---Semantic input actions delivered to the top stacked state.
---@enum InputAction
input.ACTION = {
    -- gameplay
    INTERACT = "interact",
    HANDBRAKE = "handbrake",
    DIRECTORY = "directory",
    JUMP = "jump",
    TOGGLE_EDITOR = "toggle_editor",
    TOGGLE_MENU = "toggle_menu",
    PRIMARY_ATTACK = "primary_attack",
    SECONDARY_ATTACK = "secondary_attack",
    -- ui
    CONFIRM = "confirm",
    BACK = "back",
    CLICK = "click",
    NAVIGATE_UP = "navigate_up",
    NAVIGATE_DOWN = "navigate_down",
    NAVIGATE_LEFT = "navigate_left",
    NAVIGATE_RIGHT = "navigate_right",
    -- editor
    EDITOR_PRIMARY = "editor_primary",
    EDITOR_SECONDARY = "editor_secondary",
    EDITOR_TOGGLE_ERASE = "editor_toggle_erase",
    EDITOR_PICK = "editor_pick",
    EDITOR_APEX_DOWN = "editor_apex_down",
    EDITOR_APEX_UP = "editor_apex_up",
    EDITOR_TOOL_BLOCK = "editor_tool_block",
    EDITOR_TOOL_STICKER = "editor_tool_sticker",
    EDITOR_TOOL_HUSK = "editor_tool_husk",
    EDITOR_TOOL_SOUL = "editor_tool_soul",
    EDITOR_TOOL_TERRAIN = "editor_tool_terrain",
    EDITOR_ITEM_PREV = "editor_item_prev",
    EDITOR_ITEM_NEXT = "editor_item_next",
    EDITOR_ZSPAN_DOWN = "editor_zspan_down",
    EDITOR_ZSPAN_UP = "editor_zspan_up",
    EDITOR_BRUSH_DOWN = "editor_brush_down",
    EDITOR_BRUSH_UP = "editor_brush_up",
    EDITOR_TOGGLE_FLOAT = "editor_toggle_float",
    EDITOR_TOGGLE_GRID = "editor_toggle_grid",
    EDITOR_UNDO = "editor_undo",
    EDITOR_REDO = "editor_redo",
    EDITOR_SAVE = "editor_save",
    EDITOR_CLOSE = "editor_close",
}

---Second payload sent with every input action. Every bound key and mouse button sends both, so
---hold/release behavior (like hold-to-aim and button press/release) can be built on them.
---Press-only handlers should ignore RELEASED.
---@enum InputPhase
input.PHASE = {
    PRESSED = "pressed",
    RELEASED = "released",
}

---@type table<InputContext, { keys: table<string, InputAction>, mouse: table<integer, InputAction> }>
local CONTEXT_BINDINGS = {
    [input.CONTEXT.GAMEPLAY] = {
        keys = {
            [KEY_INTERACT] = input.ACTION.INTERACT,
            [KEY_HANDBRAKE] = input.ACTION.HANDBRAKE,
            [KEY_DIRECTORY] = input.ACTION.DIRECTORY,
            [KEY_JUMP] = input.ACTION.JUMP,
            [KEY_EDITOR] = input.ACTION.TOGGLE_EDITOR,
            [KEY_MENU] = input.ACTION.TOGGLE_MENU,
            [KEY_SECONDARY_ATTACK] = input.ACTION.SECONDARY_ATTACK,
            [KEY_SECONDARY_ATTACK_ALT] = input.ACTION.SECONDARY_ATTACK,
        },
        mouse = {
            [MOUSE_PRIMARY] = input.ACTION.PRIMARY_ATTACK,
        },
    },
    [input.CONTEXT.EDITOR] = {
        keys = {
            [KEY_EDITOR] = input.ACTION.EDITOR_CLOSE,
            [KEY_MENU] = input.ACTION.EDITOR_CLOSE,
            ["x"] = input.ACTION.EDITOR_TOGGLE_ERASE,
            ["p"] = input.ACTION.EDITOR_PICK,
            ["q"] = input.ACTION.EDITOR_APEX_DOWN,
            ["e"] = input.ACTION.EDITOR_APEX_UP,
            ["1"] = input.ACTION.EDITOR_TOOL_BLOCK,
            ["2"] = input.ACTION.EDITOR_TOOL_STICKER,
            ["3"] = input.ACTION.EDITOR_TOOL_HUSK,
            ["4"] = input.ACTION.EDITOR_TOOL_SOUL,
            ["5"] = input.ACTION.EDITOR_TOOL_TERRAIN,
            ["["] = input.ACTION.EDITOR_ITEM_PREV,
            ["]"] = input.ACTION.EDITOR_ITEM_NEXT,
            ["-"] = input.ACTION.EDITOR_ZSPAN_DOWN,
            ["="] = input.ACTION.EDITOR_ZSPAN_UP,
            ["9"] = input.ACTION.EDITOR_BRUSH_DOWN,
            ["0"] = input.ACTION.EDITOR_BRUSH_UP,
            ["f"] = input.ACTION.EDITOR_TOGGLE_FLOAT,
            ["g"] = input.ACTION.EDITOR_TOGGLE_GRID,
            ["z"] = input.ACTION.EDITOR_UNDO,
            ["y"] = input.ACTION.EDITOR_REDO,
            ["f5"] = input.ACTION.EDITOR_SAVE,
        },
        mouse = {
            [MOUSE_PRIMARY] = input.ACTION.EDITOR_PRIMARY,
            [MOUSE_SECONDARY] = input.ACTION.EDITOR_SECONDARY,
            [MOUSE_MIDDLE] = input.ACTION.EDITOR_PICK,
        },
    },
    [input.CONTEXT.UI] = {
        keys = {
            [KEY_MENU] = input.ACTION.BACK,
            [KEY_INTERACT] = input.ACTION.INTERACT,
            [KEY_DIRECTORY] = input.ACTION.DIRECTORY,
            [KEY_CONFIRM] = input.ACTION.CONFIRM,
            [KEY_CONFIRM_ALT] = input.ACTION.CONFIRM,
            [KEY_UP] = input.ACTION.NAVIGATE_UP,
            [KEY_DOWN] = input.ACTION.NAVIGATE_DOWN,
            [KEY_LEFT] = input.ACTION.NAVIGATE_LEFT,
            [KEY_RIGHT] = input.ACTION.NAVIGATE_RIGHT,
            [KEY_NAV_UP] = input.ACTION.NAVIGATE_UP,
            [KEY_NAV_DOWN] = input.ACTION.NAVIGATE_DOWN,
            [KEY_NAV_LEFT] = input.ACTION.NAVIGATE_LEFT,
            [KEY_NAV_RIGHT] = input.ACTION.NAVIGATE_RIGHT,
        },
        mouse = {
            [MOUSE_PRIMARY] = input.ACTION.CLICK,
        },
    },
}

-- Keys (strings) and mouse buttons (integers) held by scripted dev input (`dev/scenario.lua`).
-- Always empty in normal runs; held queries treat these like physical presses.
---@type table<string|integer, boolean>
local virtualDown = {}

-- Screen-space cursor set by scripted dev input (`dev/scenario.lua`); nil in normal runs.
---@type { x: number, y: number }?
local virtualMouse = nil

-- When false (scripted scenario runs), held queries and cursor reads ignore physical hardware.
local hardwareInputEnabled = true

---Return whether a keyboard key is physically or virtually held down.
---@param key string
---@return boolean
local function isKeyDown(key)
    return virtualDown[key] == true or (hardwareInputEnabled and love.keyboard.isDown(key))
end

---Return whether a mouse button is physically or virtually held down.
---@param button integer
---@return boolean
local function isMouseDown(button)
    return virtualDown[button] == true or (hardwareInputEnabled and love.mouse.isDown(button))
end

---Resolve a physical key or mouse button in the top state's context and dispatch it.
---@param device "keys"|"mouse"
---@param binding string|integer Key constant or mouse button.
---@param phase InputPhase
---@return nil
local function dispatchBoundAction(device, binding, phase)
    local topState = GStateStack:peek()
    if not topState or not topState.inputContext then
        return
    end

    local bindings = CONTEXT_BINDINGS[topState.inputContext]
    local action = bindings and bindings[device][binding]
    if not action then
        return
    end

    GStateStack:handleInput(action, phase)
end

---Return whether any binding for `action` is currently held within a binding table.
---@param bindings { keys: table<string, InputAction>, mouse: table<integer, InputAction> }
---@param action InputAction
---@return boolean
local function isActionDownInBindings(bindings, action)
    for key, boundAction in pairs(bindings.keys) do
        if boundAction == action and isKeyDown(key) then
            return true
        end
    end

    for button, boundAction in pairs(bindings.mouse) do
        if boundAction == action and isMouseDown(button) then
            return true
        end
    end

    return false
end

---Handle global shortcuts and route a key press to the top state.
---@param key string LOVE key constant (e.g. "return", "escape")
---@param isRepeat? boolean True for an automatic key repeat.
---@return nil
function input:keyPressed(key, isRepeat)
    -- Only UI contexts accept automatic key repeats; global shortcuts and gameplay/editor actions require fresh presses.
    if isRepeat then
        local topState = GStateStack:peek()
        if topState and topState.inputContext == input.CONTEXT.UI then
            dispatchBoundAction("keys", key, input.PHASE.PRESSED)
        end
        return
    end

    if key == KEY_DEBUG_COLLIDERS then
        Herald.decree(Events.GAME_DEBUG_COLLIDERS)
        return
    end

    if key == KEY_DEBUG_MENU then
        Herald.decree(Events.GAME_DEBUG_TOGGLED)
        return
    end

    -- Support Cmd+S / Ctrl+S saving inside the editor without conflicting with WASD `s` panning.
    if key == "s" then
        local topState = GStateStack:peek()
        local modDown = isKeyDown("lgui") or isKeyDown("rgui") or isKeyDown("lctrl") or isKeyDown("rctrl")
        if topState and topState.inputContext == input.CONTEXT.EDITOR and modDown then
            GStateStack:handleInput(input.ACTION.EDITOR_SAVE, input.PHASE.PRESSED)
            return
        end
    end

    dispatchBoundAction("keys", key, input.PHASE.PRESSED)
end

---Route a bound key release to the top state.
---@param key string LOVE key constant
---@return nil
function input:keyReleased(key)
    dispatchBoundAction("keys", key, input.PHASE.RELEASED)
end

---Route a bound mouse button press to the top state.
---@param button integer LOVE mouse button (1 = left, 2 = right)
---@return nil
function input:mousePressed(button)
    dispatchBoundAction("mouse", button, input.PHASE.PRESSED)
end

---Route a bound mouse button release to the top state.
---@param button integer LOVE mouse button (1 = left, 2 = right)
---@return nil
function input:mouseReleased(button)
    dispatchBoundAction("mouse", button, input.PHASE.RELEASED)
end

---Record printable text input for global command sequences.
---@param text string
---@return nil
function input:textInput(text)
    self.commandBuffer = (self.commandBuffer .. text):sub(-#QUIT_COMMAND)

    if self.commandBuffer == QUIT_COMMAND then
        love.event.quit()
        self.commandBuffer = ""
    end
end

---Mark a key or mouse button as held (or released) by scripted dev input.
---Only sets held state; callers still route the press/release through `keyPressed` etc.
---@param binding string|integer LOVE key constant or mouse button.
---@param isDown boolean
---@return nil
function input.setVirtualDown(binding, isDown)
    virtualDown[binding] = isDown or nil
end

---Pin the cursor to a screen-pixel position for scripted dev input, or pass nil to use the real mouse.
---@param x? number
---@param y? number
---@return nil
function input.setVirtualMousePosition(x, y)
    virtualMouse = x and { x = x, y = y } or nil
end

---Enable or disable physical keyboard/mouse polling (disabled by scripted dev scenarios).
---@param enabled boolean
---@return nil
function input.setHardwareInputEnabled(enabled)
    hardwareInputEnabled = enabled
end

---Return the mouse cursor position in screen pixels.
---@return number screenX
---@return number screenY
function input.getMousePosition()
    if virtualMouse then
        return virtualMouse.x, virtualMouse.y
    end
    if not hardwareInputEnabled then
        return 0, 0
    end

    return love.mouse.getPosition()
end

---Return whether any key or mouse button bound to `action` is currently held.
---Checks only `context` when given, or all contexts when omitted.
---Lets holders of press/release actions recover when the release went to another state.
---@param action InputAction
---@param context? InputContext
---@return boolean
function input.isActionDown(action, context)
    if context then
        local bindings = CONTEXT_BINDINGS[context]
        return bindings ~= nil and isActionDownInBindings(bindings, action)
    end

    for _, bindings in pairs(CONTEXT_BINDINGS) do
        if isActionDownInBindings(bindings, action) then
            return true
        end
    end

    return false
end

---Return the current directional input as a normalized direction vector.
---@return number dirX  -1, 0, or 1
---@return number dirY  -1, 0, or 1
---@return boolean isMoving  true if any directional key is held
function input.getDirection()
    local moveUp = isKeyDown(KEY_UP)
    local moveDown = isKeyDown(KEY_DOWN)
    local moveLeft = isKeyDown(KEY_LEFT)
    local moveRight = isKeyDown(KEY_RIGHT)

    local dirX = (moveRight and 1 or 0) - (moveLeft and 1 or 0)
    local dirY = (moveDown and 1 or 0) - (moveUp and 1 or 0)
    local isMoving = moveUp or moveDown or moveLeft or moveRight

    return dirX, dirY, isMoving
end

return input
