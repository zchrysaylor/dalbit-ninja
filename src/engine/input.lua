---Keyboard and mouse input manager.

local QUIT_COMMAND = ":q"

-- Bindings from physical keys/buttons to state input actions.
---@type table<string, InputAction>
local KEY_ACTIONS = {
    [KEY_INTERACT] = Events.INPUT_ACTION.INTERACT,
    [KEY_MENU] = Events.INPUT_ACTION.TOGGLE_MENU,
    [KEY_PAUSE] = Events.INPUT_ACTION.TOGGLE_PAUSE,
    [KEY_SECONDARY_ATTACK] = Events.INPUT_ACTION.SECONDARY_ATTACK,
    [KEY_SECONDARY_ATTACK_ALT] = Events.INPUT_ACTION.SECONDARY_ATTACK,
}

---@type table<integer, InputAction>
local MOUSE_ACTIONS = {
    [MOUSE_PRIMARY] = Events.INPUT_ACTION.PRIMARY_ATTACK,
}

-- Keys (strings) and mouse buttons (integers) held by scripted dev input (`dev/scenario.lua`).
-- Always empty in normal runs; held queries treat these like physical presses.
---@type table<string|integer, boolean>
local virtualDown = {}

---@param key string
---@return boolean
local function isKeyDown(key)
    return virtualDown[key] == true or love.keyboard.isDown(key)
end

---@param button integer
---@return boolean
local function isMouseDown(button)
    return virtualDown[button] == true or love.mouse.isDown(button)
end

---Send the action bound to a key/button, if any, to the top stacked state's scoped input event.
---@param bindings table<string|integer, InputAction> `KEY_ACTIONS` or `MOUSE_ACTIONS`.
---@param binding string|integer Key constant or mouse button.
---@param phase InputPhase
---@return nil
local function decreeBoundAction(bindings, binding, phase)
    local action = bindings[binding]
    local topState = GStateStack:peek()
    if not action or not topState then
        return
    end

    Herald.decree(Events.STATE_INPUT_PREFIX .. topState.stateName, action, phase)
end

---@class input
---@field keysPressed table<string, boolean> Keys pressed this frame, cleared each update
---@field commandBuffer string Recently typed text for global command sequences
local input = {}
input.keysPressed = {}
input.commandBuffer = ""

---Record a key press for the current frame and handle global shortcuts.
---@param key string LOVE key constant (e.g. "return", "escape")
---@return nil
function input:keyPressed(key)
    self.keysPressed[key] = true

    -- TODO: refactor so that esc can be used for different cases, like closing a menu
    -- exit the game
    if key == "escape" then
        love.event.quit()
    end

    if key == KEY_DEBUG_COLLIDERS then
        Herald.decree(Events.GAME_DEBUG_COLLIDERS)
        return
    end

    if key == KEY_DEBUG_MENU then
        Herald.decree(Events.GAME_DEBUG_TOGGLED)
        return
    end

    decreeBoundAction(KEY_ACTIONS, key, Events.INPUT_PHASE.PRESSED)
end

---Route a bound key release to the top state.
---@param key string LOVE key constant
---@return nil
function input:keyReleased(key)
    decreeBoundAction(KEY_ACTIONS, key, Events.INPUT_PHASE.RELEASED)
end

---Route a bound mouse button press to the top state.
---@param button integer LOVE mouse button (1 = left, 2 = right)
---@return nil
function input:mousePressed(button)
    decreeBoundAction(MOUSE_ACTIONS, button, Events.INPUT_PHASE.PRESSED)
end

---Route a bound mouse button release to the top state.
---@param button integer LOVE mouse button (1 = left, 2 = right)
---@return nil
function input:mouseReleased(button)
    decreeBoundAction(MOUSE_ACTIONS, button, Events.INPUT_PHASE.RELEASED)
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

---Return whether the given key was pressed this frame.
---@param key string LOVE key constant (e.g. "return", "space")
---@return boolean
function input:wasPressed(key)
    return self.keysPressed[key] or false
end

---@param dt number Delta time in seconds
---@return nil
function input:update(dt)
    self.keysPressed = {}
end

---Mark a key or mouse button as held (or released) by scripted dev input.
---Only sets held state; callers still route the press/release through `keyPressed` etc.
---@param binding string|integer LOVE key constant or mouse button.
---@param isDown boolean
---@return nil
function input.setVirtualDown(binding, isDown)
    virtualDown[binding] = isDown or nil
end

---Return whether any key or mouse button bound to the action is currently held.
---Lets holders of press/release actions recover when the release went to another state.
---@param action InputAction
---@return boolean
function input.isActionDown(action)
    for key, boundAction in pairs(KEY_ACTIONS) do
        if boundAction == action and isKeyDown(key) then
            return true
        end
    end

    for button, boundAction in pairs(MOUSE_ACTIONS) do
        if boundAction == action and isMouseDown(button) then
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
