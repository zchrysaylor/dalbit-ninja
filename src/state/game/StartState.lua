local BaseState = require("src.state.BaseState")

---Title screen state.
---@class StartState : BaseState
---@field inputContext InputContext
local StartState = {}
StartState.__index = StartState
setmetatable(StartState, { __index = BaseState })

---@type string
StartState.STATE_NAME = "start"

---Handle title screen confirm and menu actions.
---@param action InputAction
---@param phase InputPhase
---@return nil
function StartState:handleInput(action, phase)
    if phase ~= Input.PHASE.PRESSED or Transition.isActive then
        return
    end

    if action == Input.ACTION.CONFIRM then
        Transition.fade(FADE_RATE, function()
            GStateStack:pop()
            GStateStack:push(PlayState.new())
        end)
    elseif action == Input.ACTION.BACK then
        GStateStack:push(MenuState.new({ title = "Menu", closeLabel = "Back" }))
    end
end

---Render the title screen.
---@return nil
function StartState:draw()
    -- TODO: draw dark moon texture as background
    love.graphics.clear(love.math.colorFromBytes(42, 42, 46))

    Util.safeDraw(function()
        local screenWidth = View.getWidth()
        local screenHeight = View.getHeight()
        local scale = View.getScale()
        local unit = scale / 5
        local titleText = "Dalbit\nNinja"
        local titleFont = Fonts.get("startTitle", scale)
        local subtitleFont = Fonts.get("startPrompt", scale)

        local titleHeight = titleFont:getHeight() * titleFont:getLineHeight() * 2
        local gap = math.floor(128 * unit + 0.5)
        local verticalOffset = screenHeight * 0.16
        local titleY = math.floor((screenHeight - titleHeight) / 2 - verticalOffset)
        local subtitleY = math.floor(titleY + titleHeight + gap)
        local farX = math.max(2, math.floor(8 * unit + 0.5))
        local farY = math.max(2, math.floor(10 * unit + 0.5))
        local midX = math.max(1, math.floor(4 * unit + 0.5))
        local midY = math.max(1, math.floor(5 * unit + 0.5))

        love.graphics.setFont(titleFont)

        -- farthest layer
        love.graphics.setColor(love.math.colorFromBytes(162, 135, 138))
        love.graphics.printf(titleText, farX, titleY + farY, screenWidth, "center")

        -- middle layer
        love.graphics.setColor(love.math.colorFromBytes(176, 158, 160))
        love.graphics.printf(titleText, midX, titleY + midY, screenWidth, "center")

        -- closest layer
        love.graphics.setColor(love.math.colorFromBytes(218, 206, 211))
        love.graphics.printf(titleText, 0, titleY, screenWidth, "center")

        love.graphics.setColor(love.math.colorFromBytes(218, 206, 211))
        love.graphics.setFont(subtitleFont)
        love.graphics.printf("Press Enter", 0, subtitleY, screenWidth, "center")
    end)

    Transition.draw()
end

---Create a new StartState
---@return StartState
function StartState.new()
    local self = BaseState.new(StartState)
    self.stateName = StartState.STATE_NAME
    self.inputContext = Input.CONTEXT.UI
    return self
end

return StartState
