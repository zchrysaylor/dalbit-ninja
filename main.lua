love.graphics.setDefaultFilter("nearest", "nearest", 1)

---Return a flag's value (separate or after `=`), an empty string for a trailing flag, or nil if absent.
---@param args string[]
---@param flag string
---@return string?
local function getArgValue(args, flag)
    local prefix = flag .. "="
    for i, value in ipairs(args) do
        if value == flag then
            return args[i + 1] or ""
        end
        if value:sub(1, #prefix) == prefix then
            return value:sub(#prefix + 1)
        end
    end

    return nil
end

-- dev-only: tests and --sync-loaded-art keep art/loaded.txt in step with the art that src.deps opens
if getArgValue(arg, "--test") or getArgValue(arg, "--sync-loaded-art") then
    require("dev.loadedArt").record()
end

require("src.deps")

---Initialize the window, state stack, or dev runners on startup.
---@param args string[] Command-line arguments after the game path.
---@return nil
function love.load(args)
    love.window.setTitle("Dalbit Ninja")
    GStateStack = StateStack.new()

    if getArgValue(args, "--sync-loaded-art") then
        local current = require("dev.loadedArt").sync()
        print(current and "art/loaded.txt is already current" or "Updated art/loaded.txt")
        love.event.quit(0)
        return
    end

    local filter = getArgValue(args, "--test")
    if filter then
        require("dev.test").run(filter ~= "" and filter or nil)
        return
    end

    local scenarioName = getArgValue(args, "--scenario")
    if scenarioName then
        -- dev-only scripted playtest; sets up its own window, seed, and update loop
        require("dev.scenario").start(scenarioName, {
            hz = getArgValue(args, "--hz"),
            sheet = getArgValue(args, "--sheet") ~= nil,
        })
        return
    end

    -- dev runners returned above, so they keep in-memory storage and default settings
    Storage.useDisk()
    Settings.load()
    Settings.applyWindow()
    love.keyboard.setKeyRepeat(true) -- holding an arrow keeps moving a menu slider
    GStateStack:push(StartState.new())
end

---Recompute camera zoom and scale-aware fonts when the window is resized.
---@param w number
---@param h number
---@return nil
function love.resize(w, h)
    local scale = View.getScale()
    Lens.setZoom(scale)
    Fonts.rebuild(scale)
end

---Forward keyboard presses to the input manager.
---@param key string
---@param scancode string
---@param isrepeat boolean
---@return nil
function love.keypressed(key, scancode, isrepeat)
    Input:keyPressed(key, isrepeat)
end

---Forward keyboard releases to the input manager.
---@param key string
---@return nil
function love.keyreleased(key)
    Input:keyReleased(key)
end

---Forward mouse presses to the input manager.
---@param x number
---@param y number
---@param button integer
---@return nil
function love.mousepressed(x, y, button)
    Input:mousePressed(button)
end

---Forward mouse releases to the input manager.
---@param x number
---@param y number
---@param button integer
---@return nil
function love.mousereleased(x, y, button)
    Input:mouseReleased(button)
end

---Forward printable text input to the input manager.
---@param text string
---@return nil
function love.textinput(text)
    Input:textInput(text)
end

---Forward gamepad button presses to the input manager.
---@param _joystick love.Joystick
---@param button love.GamepadButton
---@return nil
function love.gamepadpressed(_joystick, button)
    Input:gamepadPressed(button)
end

---Forward gamepad button releases to the input manager.
---@param _joystick love.Joystick
---@param button love.GamepadButton
---@return nil
function love.gamepadreleased(_joystick, button)
    Input:gamepadReleased(button)
end

---Forward gamepad axis changes to the input manager.
---@param _joystick love.Joystick
---@param axis love.GamepadAxis
---@param value number
---@return nil
function love.gamepadaxis(_joystick, axis, value)
    Input:gamepadAxis(axis, value)
end

---Tell the input manager that a controller disconnected.
---@param _joystick love.Joystick
---@return nil
function love.joystickremoved(_joystick)
    Input:gamepadRemoved()
end

---Forward mouse movement to the input manager.
---@param _x number
---@param _y number
---@param dx number
---@param dy number
---@return nil
function love.mousemoved(_x, _y, dx, dy)
    Input:mouseMoved(dx, dy)
end

---Advance audio in real time, then UI tweens and the top game state with long frames clamped to `MAX_DT`.
---@param dt number
---@return nil
function love.update(dt)
    Audio.update(dt)
    dt = math.min(dt, MAX_DT)
    GUiFlux:update(dt)
    GStateStack:update(dt)
end

---Store settings and unsaved progress before the game closes.
---@return nil
function love.quit()
    Settings.save()
    Save.flush()
end

---Render the state stack and any enabled debug overlays.
---@return nil
function love.draw()
    GStateStack:draw()

    if Debug.showColliders or Debug.showFPS then
        Debug.drawFPS()
    end

    if Debug.showDebugMenu then
        Debug.drawMenu()
    end
end
