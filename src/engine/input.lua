---Keyboard, mouse, and gamepad input manager.
---Resolves physical inputs through the top state's input context and dispatches actions
---directly to `GStateStack:handleInput(action, phase)`.
---
---Every physical input is named by a binding string: `"key:<name>"`, `"mouse:<number>"`,
---`"button:<gamepad button>"`, or `"axis:<gamepad axis>+"` / `"axis:<gamepad axis>-"`.
---Held state is built only from events, so scripted dev input behaves exactly like hardware.

local QUIT_COMMAND = ":q"

-- An axis acts as a button: pressed past one threshold, released below a lower one so it cannot flicker.
local AXIS_PRESS_THRESHOLD = 0.4
local AXIS_RELEASE_THRESHOLD = 0.3
local AXIS_CAPTURE_THRESHOLD = 0.5
local AIM_STICK_DEADZONE = 0.25
-- squared pixels; smaller mouse movements do not take over from the gamepad
local MOUSE_ACTIVITY_DISTANCE_SQ = 4

---@alias InputDevice "kbm"|"gamepad"

---@class InputBindings
---@field kbm table<InputAction, string[]> Keyboard and mouse binding strings, primary first.
---@field gamepad table<InputAction, string[]> Gamepad binding strings, primary first.

---@class input
---@field commandBuffer string Recently typed text for global command sequences.
---@field activeDevice InputDevice Device that produced the latest input; every device stays live regardless.
local input = {}
input.commandBuffer = ""
input.activeDevice = "kbm"

---Input contexts determine how physical keys, mouse buttons, and gamepad buttons/axes map to actions.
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
    MOVE_UP = "move_up",
    MOVE_DOWN = "move_down",
    MOVE_LEFT = "move_left",
    MOVE_RIGHT = "move_right",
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

---Second payload sent with every input action. Every bound key, mouse button, gamepad button, and
---axis sends both `PRESSED` and `RELEASED`, except `EDITOR_SAVE` (via Cmd+S/Ctrl+S), which sends
---only `PRESSED`. Releases dispatch to whichever state is currently on top, so press-only handlers
---should ignore `RELEASED` and hold/release handlers should check `isActionDown` if focus may shift.
---@enum InputPhase
input.PHASE = {
    PRESSED = "pressed",
    RELEASED = "released",
}

---Default player-configurable bindings per device. Copy before changing.
---@type InputBindings
input.DEFAULT_BINDINGS = {
    kbm = {
        [input.ACTION.MOVE_UP] = { "key:" .. KEY_UP, "key:" .. KEY_NAV_UP },
        [input.ACTION.MOVE_DOWN] = { "key:" .. KEY_DOWN, "key:" .. KEY_NAV_DOWN },
        [input.ACTION.MOVE_LEFT] = { "key:" .. KEY_LEFT, "key:" .. KEY_NAV_LEFT },
        [input.ACTION.MOVE_RIGHT] = { "key:" .. KEY_RIGHT, "key:" .. KEY_NAV_RIGHT },
        [input.ACTION.JUMP] = { "key:" .. KEY_JUMP },
        [input.ACTION.PRIMARY_ATTACK] = { "mouse:" .. MOUSE_PRIMARY },
        [input.ACTION.SECONDARY_ATTACK] = { "mouse:" .. MOUSE_SECONDARY, "key:" .. KEY_SECONDARY_ATTACK },
        [input.ACTION.INTERACT] = { "key:" .. KEY_INTERACT },
        [input.ACTION.DIRECTORY] = { "key:" .. KEY_DIRECTORY },
        [input.ACTION.HANDBRAKE] = { "key:" .. KEY_HANDBRAKE },
    },
    gamepad = {
        [input.ACTION.MOVE_UP] = { "axis:lefty-", "button:dpup" },
        [input.ACTION.MOVE_DOWN] = { "axis:lefty+", "button:dpdown" },
        [input.ACTION.MOVE_LEFT] = { "axis:leftx-", "button:dpleft" },
        [input.ACTION.MOVE_RIGHT] = { "axis:leftx+", "button:dpright" },
        [input.ACTION.JUMP] = { "button:a" },
        [input.ACTION.PRIMARY_ATTACK] = { "button:x" },
        [input.ACTION.SECONDARY_ATTACK] = { "axis:triggerright+" },
        [input.ACTION.INTERACT] = { "button:y" },
        [input.ACTION.DIRECTORY] = { "button:back" },
        [input.ACTION.HANDBRAKE] = { "button:leftshoulder" },
    },
}

---Bindings the player cannot change. They win over configurable bindings in the same context, so
---no rebind can lock the player out of the menus.
---@type table<InputContext, table<string, InputAction>>
local FIXED_BINDINGS = {
    [input.CONTEXT.GAMEPLAY] = {
        ["key:" .. KEY_EDITOR] = input.ACTION.TOGGLE_EDITOR,
        ["key:" .. KEY_MENU] = input.ACTION.TOGGLE_MENU,
        ["button:start"] = input.ACTION.TOGGLE_MENU,
    },
    [input.CONTEXT.EDITOR] = {
        ["key:" .. KEY_EDITOR] = input.ACTION.EDITOR_CLOSE,
        ["key:" .. KEY_MENU] = input.ACTION.EDITOR_CLOSE,
        ["key:x"] = input.ACTION.EDITOR_TOGGLE_ERASE,
        ["key:p"] = input.ACTION.EDITOR_PICK,
        ["key:q"] = input.ACTION.EDITOR_APEX_DOWN,
        ["key:e"] = input.ACTION.EDITOR_APEX_UP,
        ["key:1"] = input.ACTION.EDITOR_TOOL_BLOCK,
        ["key:2"] = input.ACTION.EDITOR_TOOL_STICKER,
        ["key:3"] = input.ACTION.EDITOR_TOOL_HUSK,
        ["key:4"] = input.ACTION.EDITOR_TOOL_SOUL,
        ["key:5"] = input.ACTION.EDITOR_TOOL_TERRAIN,
        ["key:["] = input.ACTION.EDITOR_ITEM_PREV,
        ["key:]"] = input.ACTION.EDITOR_ITEM_NEXT,
        ["key:-"] = input.ACTION.EDITOR_ZSPAN_DOWN,
        ["key:="] = input.ACTION.EDITOR_ZSPAN_UP,
        ["key:9"] = input.ACTION.EDITOR_BRUSH_DOWN,
        ["key:0"] = input.ACTION.EDITOR_BRUSH_UP,
        ["key:f"] = input.ACTION.EDITOR_TOGGLE_FLOAT,
        ["key:g"] = input.ACTION.EDITOR_TOGGLE_GRID,
        ["key:z"] = input.ACTION.EDITOR_UNDO,
        ["key:y"] = input.ACTION.EDITOR_REDO,
        ["key:f5"] = input.ACTION.EDITOR_SAVE,
        ["mouse:" .. MOUSE_PRIMARY] = input.ACTION.EDITOR_PRIMARY,
        ["mouse:" .. MOUSE_SECONDARY] = input.ACTION.EDITOR_SECONDARY,
        ["mouse:" .. MOUSE_MIDDLE] = input.ACTION.EDITOR_PICK,
    },
    [input.CONTEXT.UI] = {
        ["key:" .. KEY_MENU] = input.ACTION.BACK,
        ["key:" .. KEY_CONFIRM] = input.ACTION.CONFIRM,
        ["key:" .. KEY_CONFIRM_ALT] = input.ACTION.CONFIRM,
        ["key:" .. KEY_UP] = input.ACTION.NAVIGATE_UP,
        ["key:" .. KEY_NAV_UP] = input.ACTION.NAVIGATE_UP,
        ["key:" .. KEY_DOWN] = input.ACTION.NAVIGATE_DOWN,
        ["key:" .. KEY_NAV_DOWN] = input.ACTION.NAVIGATE_DOWN,
        ["key:" .. KEY_LEFT] = input.ACTION.NAVIGATE_LEFT,
        ["key:" .. KEY_NAV_LEFT] = input.ACTION.NAVIGATE_LEFT,
        ["key:" .. KEY_RIGHT] = input.ACTION.NAVIGATE_RIGHT,
        ["key:" .. KEY_NAV_RIGHT] = input.ACTION.NAVIGATE_RIGHT,
        ["mouse:" .. MOUSE_PRIMARY] = input.ACTION.CLICK,
        ["button:a"] = input.ACTION.CONFIRM,
        ["button:b"] = input.ACTION.BACK,
        ["button:start"] = input.ACTION.BACK,
        ["button:dpup"] = input.ACTION.NAVIGATE_UP,
        ["button:dpdown"] = input.ACTION.NAVIGATE_DOWN,
        ["button:dpleft"] = input.ACTION.NAVIGATE_LEFT,
        ["button:dpright"] = input.ACTION.NAVIGATE_RIGHT,
        ["axis:lefty-"] = input.ACTION.NAVIGATE_UP,
        ["axis:lefty+"] = input.ACTION.NAVIGATE_DOWN,
        ["axis:leftx-"] = input.ACTION.NAVIGATE_LEFT,
        ["axis:leftx+"] = input.ACTION.NAVIGATE_RIGHT,
    },
}

---Configurable actions active in each context.
---@type table<InputContext, InputAction[]>
local CONFIGURABLE_ACTIONS = {
    [input.CONTEXT.GAMEPLAY] = {
        input.ACTION.MOVE_UP,
        input.ACTION.MOVE_DOWN,
        input.ACTION.MOVE_LEFT,
        input.ACTION.MOVE_RIGHT,
        input.ACTION.JUMP,
        input.ACTION.PRIMARY_ATTACK,
        input.ACTION.SECONDARY_ATTACK,
        input.ACTION.INTERACT,
        input.ACTION.DIRECTORY,
        input.ACTION.HANDBRAKE,
    },
    [input.CONTEXT.EDITOR] = {},
    [input.CONTEXT.UI] = { input.ACTION.INTERACT, input.ACTION.DIRECTORY },
}

---UI actions repeated while their key is held. Confirm and back need a fresh press, so holding a key
---never activates something in the menu it just opened.
---@type table<InputAction, boolean>
local REPEATABLE_ACTIONS = {
    [input.ACTION.NAVIGATE_UP] = true,
    [input.ACTION.NAVIGATE_DOWN] = true,
    [input.ACTION.NAVIGATE_LEFT] = true,
    [input.ACTION.NAVIGATE_RIGHT] = true,
}

---Bindings the player may not assign to an action.
---@type table<string, boolean>
local RESERVED_BINDINGS = {
    ["key:" .. KEY_DEBUG_COLLIDERS] = true,
    ["key:" .. KEY_DEBUG_MENU] = true,
    ["key:" .. KEY_EDITOR] = true,
    ["key:" .. KEY_MENU] = true,
    ["key:" .. KEY_CONFIRM] = true,
    ["key:" .. KEY_CONFIRM_ALT] = true,
    ["button:start"] = true,
    ["button:guide"] = true,
}

---@type table<InputDevice, string[]>
local DEVICE_BINDING_PATTERNS = {
    kbm = { "^key:.+$", "^mouse:%d+$" },
    gamepad = { "^button:%w+$", "^axis:%a+[+-]$" },
}

---Binding shown in prompts for actions the player cannot rebind.
---@type table<InputDevice, table<InputAction, string>>
local FIXED_PROMPT_BINDINGS = {
    kbm = {
        [input.ACTION.TOGGLE_EDITOR] = "key:" .. KEY_EDITOR,
        [input.ACTION.TOGGLE_MENU] = "key:" .. KEY_MENU,
        [input.ACTION.CONFIRM] = "key:" .. KEY_CONFIRM,
        [input.ACTION.BACK] = "key:" .. KEY_MENU,
    },
    gamepad = {
        [input.ACTION.TOGGLE_MENU] = "button:start",
        [input.ACTION.CONFIRM] = "button:a",
        [input.ACTION.BACK] = "button:b",
    },
}

-- Prompt-only token covering all four menu directions.
local NAVIGATE_PROMPT = "navigate"
---@type table<InputDevice, string>
local NAVIGATE_LABELS = { kbm = "Arrows", gamepad = "D-pad" }

---Bindings missing here are labeled from their own name (see `formatBinding`).
---@type table<string, string>
local BINDING_LABELS = {
    ["key:escape"] = "Esc",
    ["key:return"] = "Enter",
    ["key:kpenter"] = "Enter",
    ["key:lshift"] = "L-Shift",
    ["key:rshift"] = "R-Shift",
    ["key:lctrl"] = "L-Ctrl",
    ["key:rctrl"] = "R-Ctrl",
    ["key:lalt"] = "L-Alt",
    ["key:ralt"] = "R-Alt",
    ["key:lgui"] = "L-Cmd",
    ["key:rgui"] = "R-Cmd",
    ["mouse:1"] = "LMB",
    ["mouse:2"] = "RMB",
    ["mouse:3"] = "MMB",
    ["button:back"] = "Select",
    ["button:leftshoulder"] = "LB",
    ["button:rightshoulder"] = "RB",
    ["button:leftstick"] = "L3",
    ["button:rightstick"] = "R3",
    ["button:dpup"] = "D-pad Up",
    ["button:dpdown"] = "D-pad Down",
    ["button:dpleft"] = "D-pad Left",
    ["button:dpright"] = "D-pad Right",
    ["axis:lefty-"] = "L-Stick Up",
    ["axis:lefty+"] = "L-Stick Down",
    ["axis:leftx-"] = "L-Stick Left",
    ["axis:leftx+"] = "L-Stick Right",
    ["axis:righty-"] = "R-Stick Up",
    ["axis:righty+"] = "R-Stick Down",
    ["axis:rightx-"] = "R-Stick Left",
    ["axis:rightx+"] = "R-Stick Right",
    ["axis:triggerleft+"] = "LT",
    ["axis:triggerright+"] = "RT",
}

---@class InputCapture
---@field device InputDevice Device whose next input is captured.
---@field onCapture fun(binding: string?) Receives the captured binding, or nil when cancelled.
---@field ignoredAxes table<string, boolean> Axis bindings held since before the capture started.

---@type InputBindings
local bindings = Util.deepCopy(input.DEFAULT_BINDINGS)

---Action of every binding in each context, rebuilt whenever `bindings` changes.
---@type table<InputContext, table<string, InputAction>>
local contextActions = {}

---Bindings currently held down.
---@type table<string, boolean>
local down = {}

---Latest raw value of each gamepad axis.
---@type table<string, number>
local axisValues = {}

---Axis bindings past their press threshold. Unlike `down`, includes ones swallowed by a capture.
---@type table<string, boolean>
local axisHeld = {}

---@type InputCapture?
local capture = nil

---Key pressed during a capture. Its text events arrive after the press, so they are dropped until release.
---@type string?
local capturedKey = nil

---Screen-space cursor set by scripted dev input (`dev/scenario.lua`); nil in normal runs.
---@type { x: number, y: number }?
local virtualMouse = nil

-- When false (scripted scenario runs), cursor reads ignore the real mouse.
local hardwareInputEnabled = true

---Rebuild the binding-to-action table of every context from the fixed and configurable bindings.
---@return nil
local function rebuildContextActions()
    for context, fixed in pairs(FIXED_BINDINGS) do
        local actions = {}
        for binding, action in pairs(fixed) do
            actions[binding] = action
        end
        for _, deviceBindings in pairs(bindings) do
            for _, action in ipairs(CONFIGURABLE_ACTIONS[context]) do
                for _, binding in ipairs(deviceBindings[action] or {}) do
                    actions[binding] = actions[binding] or action
                end
            end
        end
        contextActions[context] = actions
    end
end

rebuildContextActions()

---Resolve a binding in the top state's context and dispatch its action.
---@param binding string
---@param phase InputPhase
---@return nil
local function dispatchBoundAction(binding, phase)
    local topState = GStateStack:peek()
    if not topState or not topState.inputContext then
        return
    end

    local action = contextActions[topState.inputContext][binding]
    if action then
        GStateStack:handleInput(action, phase)
    end
end

---Mark a binding as held and dispatch its press.
---@param binding string
---@return nil
local function press(binding)
    down[binding] = true
    dispatchBoundAction(binding, input.PHASE.PRESSED)
end

---Clear a held binding and dispatch its release. Does nothing when the press was never delivered
---(for example, swallowed by a capture).
---@param binding string
---@return nil
local function release(binding)
    if not down[binding] then
        return
    end
    down[binding] = nil
    dispatchBoundAction(binding, input.PHASE.RELEASED)
end

---End the active capture and report its result.
---@param binding? string Captured binding, or nil when cancelled.
---@return nil
local function finishCapture(binding)
    local onCapture = assert(capture, "No input capture is active").onCapture
    capture = nil
    onCapture(binding)
end

---Cancel the active capture, reporting nil to its callback. Does nothing when none is active.
---@return nil
function input.cancelCapture()
    if capture then
        finishCapture(nil)
    end
end

---Return whether the player may assign `binding` to an action on `device`.
---@param device InputDevice
---@param binding any
---@return boolean
function input.isBindable(device, binding)
    if type(binding) ~= "string" or RESERVED_BINDINGS[binding] then
        return false
    end
    for _, pattern in ipairs(DEVICE_BINDING_PATTERNS[device]) do
        if binding:match(pattern) then
            return true
        end
    end
    return false
end

---Finish the active capture with `binding` if the player may assign it on the captured device.
---@param device InputDevice Device that produced the binding.
---@param binding string
---@return nil
local function offerCapture(device, binding)
    if capture and capture.device == device and input.isBindable(device, binding) then
        finishCapture(binding)
    end
end

---Press or release one direction of an axis when its value crosses a threshold.
---@param axis string
---@param sign 1|-1 Direction to update.
---@param value number
---@return nil
local function updateAxisDirection(axis, sign, value)
    local binding = "axis:" .. axis .. (sign > 0 and "+" or "-")
    local magnitude = value * sign

    if axisHeld[binding] and magnitude < AXIS_RELEASE_THRESHOLD then
        axisHeld[binding] = nil
        if capture then
            capture.ignoredAxes[binding] = nil
        end
        release(binding)
    elseif not axisHeld[binding] and magnitude >= AXIS_PRESS_THRESHOLD then
        axisHeld[binding] = true
        if not capture then
            press(binding)
        end
    end

    if capture and magnitude >= AXIS_CAPTURE_THRESHOLD and not capture.ignoredAxes[binding] then
        offerCapture("gamepad", binding)
    end
end

---Return a short human-readable name for a binding.
---@param binding string
---@return string
local function formatBinding(binding)
    local label = BINDING_LABELS[binding]
    if label then
        return label
    end

    local kind, name = binding:match("^(%a+):(.+)$")
    if kind == "mouse" then
        return "Mouse " .. name
    end
    return name:sub(1, 1):upper() .. name:sub(2)
end

---Return the prompt label of an action or prompt token, or nil when it is not recognized.
---Keyboard-only actions fall back to their keyboard label when querying a gamepad.
---@param action string
---@param device InputDevice
---@return string?
local function findPromptLabel(action, device)
    if action == NAVIGATE_PROMPT then
        return NAVIGATE_LABELS[device]
    end

    local configured = bindings[device][action]
    local binding = configured and configured[1]
        or FIXED_PROMPT_BINDINGS[device][action]
        or FIXED_PROMPT_BINDINGS.kbm[action]
    return binding and formatBinding(binding)
end

---Handle global shortcuts and route a key press to the top state.
---Automatic key repeats only drive menu navigation; all other actions require a fresh press.
---@param key string LOVE key constant (e.g. "return", "escape")
---@param isRepeat? boolean True for an automatic key repeat.
---@return nil
function input:keyPressed(key, isRepeat)
    local binding = "key:" .. key
    self.activeDevice = "kbm"

    if capture then
        if isRepeat then
            return
        end
        capturedKey = key
        if key == KEY_MENU then
            input.cancelCapture()
        else
            offerCapture("kbm", binding)
        end
        return
    end

    if isRepeat then
        local topState = GStateStack:peek()
        local isUi = topState and topState.inputContext == input.CONTEXT.UI
        if down[binding] and isUi and REPEATABLE_ACTIONS[contextActions[input.CONTEXT.UI][binding]] then
            dispatchBoundAction(binding, input.PHASE.PRESSED)
        end
        return
    end

    capturedKey = nil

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
        local modDown = down["key:lgui"] or down["key:rgui"] or down["key:lctrl"] or down["key:rctrl"]
        if topState and topState.inputContext == input.CONTEXT.EDITOR and modDown then
            GStateStack:handleInput(input.ACTION.EDITOR_SAVE, input.PHASE.PRESSED)
            return
        end
    end

    press(binding)
end

---Route a bound key release to the top state.
---@param key string LOVE key constant
---@return nil
function input:keyReleased(key)
    if capturedKey == key then
        capturedKey = nil
    end
    release("key:" .. key)
end

---Route a bound mouse button press to the top state.
---@param button integer LOVE mouse button (1 = left, 2 = right)
---@return nil
function input:mousePressed(button)
    self.activeDevice = "kbm"
    if capture then
        offerCapture("kbm", "mouse:" .. button)
        return
    end
    press("mouse:" .. button)
end

---Route a bound mouse button release to the top state.
---@param button integer LOVE mouse button (1 = left, 2 = right)
---@return nil
function input:mouseReleased(button)
    release("mouse:" .. button)
end

---Switch prompts and aim to the mouse when it moves more than jitter.
---@param dx number Pixels moved horizontally.
---@param dy number Pixels moved vertically.
---@return nil
function input:mouseMoved(dx, dy)
    if dx * dx + dy * dy > MOUSE_ACTIVITY_DISTANCE_SQ then
        self.activeDevice = "kbm"
    end
end

---Route a gamepad button press to the top state.
---@param button string LOVE gamepad button (e.g. "a", "dpup")
---@return nil
function input:gamepadPressed(button)
    self.activeDevice = "gamepad"
    if capture then
        if button == "start" then
            input.cancelCapture()
        else
            offerCapture("gamepad", "button:" .. button)
        end
        return
    end
    press("button:" .. button)
end

---Route a gamepad button release to the top state.
---@param button string LOVE gamepad button (e.g. "a", "dpup")
---@return nil
function input:gamepadReleased(button)
    release("button:" .. button)
end

---Record a gamepad axis value and route its threshold crossings as presses and releases.
---@param axis string LOVE gamepad axis (e.g. "leftx", "triggerright")
---@param value number Position in [-1, 1].
---@return nil
function input:gamepadAxis(axis, value)
    axisValues[axis] = value
    if math.abs(value) >= AXIS_PRESS_THRESHOLD then
        self.activeDevice = "gamepad"
    end

    -- release the old direction before pressing the new one when the stick flicks across
    local sign = value < 0 and -1 or 1
    updateAxisDirection(axis, -sign, value)
    updateAxisDirection(axis, sign, value)
end

---Release every held gamepad input when a controller disconnects.
---@return nil
function input:gamepadRemoved()
    axisValues = {}
    axisHeld = {}
    if capture then
        capture.ignoredAxes = {}
    end

    for _, binding in ipairs(Util.sortedKeys(down)) do
        if binding:match("^button:") or binding:match("^axis:") then
            release(binding)
        end
    end
end

---Record printable text input for global command sequences.
---@param text string
---@return nil
function input:textInput(text)
    if capture or capturedKey then
        return
    end

    self.commandBuffer = (self.commandBuffer .. text):sub(-#QUIT_COMMAND)

    if self.commandBuffer == QUIT_COMMAND then
        love.event.quit()
        self.commandBuffer = ""
    end
end

---Forget all held input, any active capture, and typed text without dispatching releases.
---Bindings are kept. Lets dev tests start from a known state.
---@return nil
function input.resetState()
    down = {}
    axisValues = {}
    axisHeld = {}
    capture = nil
    capturedKey = nil
    input.commandBuffer = ""
    input.activeDevice = "kbm"
end

---Pin the cursor to a screen-pixel position for scripted dev input, or pass nil to use the real mouse.
---@param x? number
---@param y? number
---@return nil
function input.setVirtualMousePosition(x, y)
    virtualMouse = x and { x = x, y = y } or nil
end

---Enable or disable reading the real mouse cursor (disabled by scripted dev scenarios).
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

---Return whether any binding of `action` is currently held on any device.
---Checks only `context` when given, or all contexts when omitted.
---Lets holders of press/release actions recover when the release went to another state.
---@param action InputAction
---@param context? InputContext
---@return boolean
function input.isActionDown(action, context)
    for actionContext, actions in pairs(contextActions) do
        if not context or context == actionContext then
            for binding in pairs(down) do
                if actions[binding] == action then
                    return true
                end
            end
        end
    end

    return false
end

---Return the held movement input, quantized to 8 directions.
---@return number dirX  -1, 0, or 1
---@return number dirY  -1, 0, or 1
---@return boolean isMoving  true if any movement binding is held
function input.getDirection()
    local moveUp = input.isActionDown(input.ACTION.MOVE_UP, input.CONTEXT.GAMEPLAY)
    local moveDown = input.isActionDown(input.ACTION.MOVE_DOWN, input.CONTEXT.GAMEPLAY)
    local moveLeft = input.isActionDown(input.ACTION.MOVE_LEFT, input.CONTEXT.GAMEPLAY)
    local moveRight = input.isActionDown(input.ACTION.MOVE_RIGHT, input.CONTEXT.GAMEPLAY)

    local dirX = (moveRight and 1 or 0) - (moveLeft and 1 or 0)
    local dirY = (moveDown and 1 or 0) - (moveUp and 1 or 0)
    local isMoving = moveUp or moveDown or moveLeft or moveRight

    return dirX, dirY, isMoving
end

---Return the right stick direction as a unit vector.
---@return number x
---@return number y
---@return boolean isActive True when the stick is outside its deadzone; otherwise x and y are 0.
function input.getAimStick()
    local x, y = axisValues.rightx or 0, axisValues.righty or 0
    local magnitude = math.sqrt(x * x + y * y)
    if magnitude < AIM_STICK_DEADZONE then
        return 0, 0, false
    end

    return x / magnitude, y / magnitude, true
end

---Use a deep copy of `newBindings` for every configurable action.
---@param newBindings? InputBindings Defaults to a copy of `DEFAULT_BINDINGS`.
---@return nil
function input.setBindings(newBindings)
    bindings = Util.deepCopy(newBindings or input.DEFAULT_BINDINGS)
    rebuildContextActions()
end

---Return a deep copy of the active configurable bindings.
---@return InputBindings
function input.getBindings()
    return Util.deepCopy(bindings)
end

---Make `binding` the primary binding of `action`, keeping its alternates.
---An action whose primary was `binding` takes the replaced one, so no action is left unbound. Another
---action's alternate is removed instead, so the replaced key never gains a second use.
---@param device InputDevice
---@param action InputAction
---@param binding string
---@return boolean changed False when the action, binding, or their device is not allowed.
function input.rebind(device, action, binding)
    local defaults = input.DEFAULT_BINDINGS[device]
    if not defaults or not defaults[action] or not input.isBindable(device, binding) then
        return false
    end

    local list = bindings[device][action]
    local previous = list[1]
    for _, otherList in pairs(bindings[device]) do
        for i, otherBinding in ipairs(otherList) do
            if otherBinding == binding then
                if i == 1 or otherList == list then
                    otherList[i] = previous
                else
                    table.remove(otherList, i)
                end
                break
            end
        end
    end
    list[1] = binding

    rebuildContextActions()
    return true
end

---Send the next assignable input on `device` to `onCapture` instead of the game.
---Escape and the gamepad's Start button cancel; reserved bindings and other devices are ignored.
---A stick already deflected when capture starts must return to center before it can bind.
---Calling `beginCapture` while another capture is active replaces it without invoking its callback.
---@param device InputDevice
---@param onCapture fun(binding: string?) Receives the binding, or nil when cancelled.
---@return nil
function input.beginCapture(device, onCapture)
    capture = { device = device, onCapture = onCapture, ignoredAxes = Util.deepCopy(axisHeld) }
    input.commandBuffer = ""
end

---Return the label of the primary control bound to `action`.
---Keyboard-only actions fall back to their keyboard label on a gamepad.
---@param action InputAction|"navigate" `"navigate"` names all four menu directions.
---@param device? InputDevice Defaults to `activeDevice`.
---@return string label The action name itself when it has no known control.
function input.getPromptLabel(action, device)
    return findPromptLabel(action, device or input.activeDevice) or action
end

---Replace every `{{input:<action>}}` in `text` with that action's prompt label.
---@param text string
---@param device? InputDevice Defaults to `activeDevice`.
---@return string resolved Unrecognized tokens are left as written.
function input.resolvePrompts(text, device)
    local resolved = text:gsub("{{input:([%w_]+)}}", function(action)
        return findPromptLabel(action, device or input.activeDevice)
    end)
    return resolved
end

return input
