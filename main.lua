love.graphics.setDefaultFilter("nearest", "nearest", 1)

require("src.deps")

---Return the value following a command-line flag, if present.
---@param args string[]
---@param flag string
---@return string?
local function getArgValue(args, flag)
    for i, value in ipairs(args) do
        if value == flag then
            return args[i + 1]
        end
    end

    return nil
end

---@param args string[] Command-line arguments after the game path.
---@return nil
function love.load(args)
    love.window.setTitle("Dalbit Ninja")
    GStateStack = StateStack.new()

    local scenarioName = getArgValue(args, "--scenario")
    if scenarioName then
        -- dev-only scripted playtest; sets up its own window, seed, and update loop
        require("dev.scenario").start(scenarioName)
        return
    end

    love.window.setMode(WINDOW_WIDTH, WINDOW_HEIGHT, {
        vsync = true,
        fullscreen = false,
        resizable = true,
    })
    Lens.setZoom(View.getScale())
    GStateStack:push(StartState.new())
end

---@param w number
---@param h number
---@return nil
function love.resize(w, h)
    Lens.setZoom(View.getScale())
end

---@param key string
---@return nil
function love.keypressed(key)
    Input:keyPressed(key)
end

---@param key string
---@return nil
function love.keyreleased(key)
    Input:keyReleased(key)
end

---@param x number
---@param y number
---@param button integer
---@return nil
function love.mousepressed(x, y, button)
    Input:mousePressed(button)
end

---@param x number
---@param y number
---@param button integer
---@return nil
function love.mousereleased(x, y, button)
    Input:mouseReleased(button)
end

---@param text string
---@return nil
function love.textinput(text)
    Input:textInput(text)
end

---@param dt number
---@return nil
function love.update(dt)
    Flux.update(dt)
    GStateStack:update(dt)
    Input:update(dt)
end

---@return nil
function love.draw()
    GStateStack:draw()

    if Debug.showColliders then
        Debug.drawFPS()
    end

    if Debug.showDebugMenu then
        Debug.drawMenu()
    end
end
