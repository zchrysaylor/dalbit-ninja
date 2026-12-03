---Reusable UI widgets and text layout helpers for pixel-scaled menus.
---Adding a new widget kind only requires registering one entry in `widgets.TYPES`.

local ROW_HEIGHT = 16
local INFO_ROW_HEIGHT = 10
local BUTTON_HEIGHT = 14
local BUTTON_PADDING_X = 8
local ROW_CONTROL_GAP = 10
local SLIDER_TRACK_WIDTH = 40
local SLIDER_TRACK_HEIGHT = 4
local CHOICE_VALUE_MIN_WIDTH = 22
local CHOICE_VALUE_PADDING_X = 4

---@class MenuButton
---@field kind "button"
---@field label string
---@field onSelect fun(menu: MenuView)
---@field disabled? boolean

---@class MenuSlider
---@field kind "slider"
---@field label string
---@field steps integer Number of steps between empty and full.
---@field get fun(): integer Current step, 0 to `steps`.
---@field set fun(step: integer)
---@field disabled? boolean

---@class MenuChoice
---@field kind "choice"
---@field label string
---@field options string[]
---@field get fun(): integer Index of the current option.
---@field set fun(index: integer)
---@field disabled? boolean

---@class MenuInfo
---@field kind "info"
---@field label string
---@field value string

---@alias MenuItem MenuButton|MenuSlider|MenuChoice|MenuInfo

---@class MenuRect
---@field x number
---@field y number
---@field w number
---@field h number

---Screen placement of one item, in UI pixels.
---@class MenuItemLayout : MenuRect
---@field item MenuItem
---@field index integer
---@field track? MenuRect Slider track.
---@field left? MenuRect Choice left arrow.
---@field right? MenuRect Choice right arrow.
---@field value? MenuRect Choice value text box.

---@class WidgetDrawState
---@field focused boolean
---@field pressed boolean

---@class WidgetPointerResult
---@field pressed? MenuItem
---@field dragged? MenuItem

---@alias WidgetPointerPressFn fun(placed: MenuItemLayout, x: number, y: number, menu: MenuView): WidgetPointerResult?

---@class WidgetHandler
---@field focusable fun(item: MenuItem): boolean
---@field height fun(item: MenuItem): integer
---@field minWidth fun(item: MenuItem): number
---@field layout? fun(item: MenuItem, placed: MenuItemLayout)
---@field draw fun(placed: MenuItemLayout, state: WidgetDrawState)
---@field adjust? fun(item: MenuItem, delta: integer)
---@field activate? fun(item: MenuItem, menu: MenuView)
---@field pointerPressed? WidgetPointerPressFn
---@field pointerDrag? fun(placed: MenuItemLayout, mouseX: number)

---@class uiWidgets
---@field TYPES table<string, WidgetHandler>
local widgets = {}

---Return whether a point lies inside a rectangle.
---@param rect MenuRect
---@param x number
---@param y number
---@return boolean
function widgets.contains(rect, x, y)
    return x >= rect.x and x < rect.x + rect.w and y >= rect.y and y < rect.y + rect.h
end

---Print text with a 1px drop shadow.
---@param text string
---@param x number
---@param y number
---@param color ThemeColor
---@return nil
function widgets.printShadowed(text, x, y, color)
    love.graphics.setColor(GTheme.colors.textShadow)
    love.graphics.print(text, x, y + 1)
    love.graphics.setColor(color)
    love.graphics.print(text, x, y)
end

---Return the x that centers `text` in a box, snapped to a whole pixel.
---@param font love.Font
---@param text string
---@param x number
---@param w number
---@return number
function widgets.centeredX(font, text, x, w)
    return x + math.floor((w - font:getWidth(text)) / 2)
end

---Return the y that centers one line of `font` in a box, snapped to a whole pixel.
---@param font love.Font
---@param y number
---@param h number
---@return number
function widgets.centeredY(font, y, h)
    return y + math.floor((h - font:getHeight()) / 2)
end

---Return the y that centers a line of capitals in a box, snapped to a whole pixel.
---Centers the glyphs' actual cap ink (between `bodyCapTop` and the baseline) rather than the
---full line box, which pads above capitals and below the baseline.
---@param font love.Font
---@param y number
---@param h number
---@return number
function widgets.capsCenteredY(font, y, h)
    local capTop = GTheme.metrics.bodyCapTop
    local capHeight = font:getBaseline() - capTop
    return y + math.floor((h - capHeight) / 2) - capTop
end

---Return the text color for a menu row based on disabled and focus state.
---@param disabled? boolean
---@param isFocused boolean
---@return ThemeColor
local function rowTextColor(disabled, isFocused)
    if disabled then
        return GTheme.colors.textDisabled
    elseif isFocused then
        return GTheme.colors.textFocused
    end
    return GTheme.colors.text
end

---Draw a row's left-aligned label.
---@param placed MenuItemLayout
---@param isFocused boolean
---@return nil
local function drawRowLabel(placed, isFocused)
    local font = GTheme.fonts.body
    love.graphics.setFont(font)
    widgets.printShadowed(
        placed.item.label,
        placed.x,
        widgets.capsCenteredY(font, placed.y, placed.h),
        rowTextColor(placed.item.disabled, isFocused)
    )
end

---Return the width needed to display the widest option of a choice item.
---@param item MenuChoice
---@return number
local function choiceValueWidth(item)
    local font = GTheme.fonts.body
    local widest = 0
    for _, option in ipairs(item.options) do
        widest = math.max(widest, font:getWidth(option))
    end
    return math.max(CHOICE_VALUE_MIN_WIDTH, widest + CHOICE_VALUE_PADDING_X)
end

---Set a dragged slider's value from the mouse's x over its track.
---@param placed MenuItemLayout
---@param mouseX number
---@return nil
local function setSliderFromMouse(placed, mouseX)
    local item = placed.item --[[@as MenuSlider]]
    if item.steps <= 0 then
        return
    end
    local t = (mouseX - placed.track.x) / placed.track.w
    local step = math.floor(math.max(0, math.min(1, t)) * item.steps + 0.5)
    if step ~= item.get() then
        item.set(step)
    end
end

---Cycle a choice item's selected option by `delta`, wrapping around.
---@param item MenuChoice
---@param delta integer
---@return nil
local function adjustChoice(item, delta)
    if #item.options == 0 then
        return
    end
    item.set((item.get() - 1 + delta) % #item.options + 1)
end

---@type table<string, WidgetHandler>
widgets.TYPES = {
    button = {
        focusable = function(item)
            return not item.disabled
        end,
        height = function()
            return BUTTON_HEIGHT
        end,
        minWidth = function(item)
            return GTheme.fonts.body:getWidth(item.label) + BUTTON_PADDING_X * 2
        end,
        activate = function(item, menu)
            local button = item --[[@as MenuButton]]
            button.onSelect(menu)
        end,
        pointerPressed = function(placed)
            return { pressed = placed.item }
        end,
        draw = function(placed, state)
            local item = placed.item --[[@as MenuButton]]
            local metrics = GTheme.metrics
            local skin = GTheme.buttons.normal
            local textColor = GTheme.colors.buttonText
            local textOffsetY = 0
            if item.disabled then
                skin = GTheme.buttons.disabled
                textColor = GTheme.colors.buttonTextDisabled
            elseif state.pressed then
                skin = GTheme.buttons.pressed
                textOffsetY = metrics.buttonPressedOffsetY
            elseif state.focused then
                skin = GTheme.buttons.hover
            end

            love.graphics.setColor(1, 1, 1, 1)
            skin:draw(placed.x, placed.y, placed.w, placed.h)

            local font = GTheme.fonts.body
            love.graphics.setFont(font)
            love.graphics.setColor(textColor)
            local faceH = placed.h - metrics.buttonFaceTop - metrics.buttonFaceBottom
            local textY = widgets.capsCenteredY(font, placed.y + metrics.buttonFaceTop, faceH) + textOffsetY
            love.graphics.print(item.label, widgets.centeredX(font, item.label, placed.x, placed.w), textY)
        end,
    },

    slider = {
        focusable = function(item)
            return not item.disabled
        end,
        height = function()
            return ROW_HEIGHT
        end,
        minWidth = function(item)
            local knobHalf = math.ceil(GTheme.sliderKnobs.normal:getWidth() / 2)
            return GTheme.fonts.body:getWidth(item.label) + ROW_CONTROL_GAP + SLIDER_TRACK_WIDTH + knobHalf
        end,
        layout = function(item, placed)
            local rowRight = placed.x + placed.w
            -- leave half a knob of room past the track's right end
            local knobHalf = math.ceil(GTheme.sliderKnobs.normal:getWidth() / 2)
            placed.track = {
                x = rowRight - knobHalf - SLIDER_TRACK_WIDTH,
                y = placed.y + math.floor((placed.h - SLIDER_TRACK_HEIGHT) / 2),
                w = SLIDER_TRACK_WIDTH,
                h = SLIDER_TRACK_HEIGHT,
            }
        end,
        adjust = function(item, delta)
            local slider = item --[[@as MenuSlider]]
            slider.set(math.max(0, math.min(slider.steps, slider.get() + delta)))
        end,
        pointerPressed = function(placed, mouseX)
            setSliderFromMouse(placed, mouseX)
            return { dragged = placed.item }
        end,
        pointerDrag = setSliderFromMouse,
        draw = function(placed, state)
            local item = placed.item --[[@as MenuSlider]]
            local track = placed.track
            local t = item.steps > 0 and (item.get() / item.steps) or 0

            drawRowLabel(placed, state.focused)

            love.graphics.setColor(GTheme.colors.sliderTrackOutline)
            love.graphics.rectangle("fill", track.x - 1, track.y - 1, track.w + 2, track.h + 2)
            love.graphics.setColor(GTheme.colors.sliderTrack)
            love.graphics.rectangle("fill", track.x, track.y, track.w, track.h)
            love.graphics.setColor(item.disabled and GTheme.colors.sliderFillDisabled or GTheme.colors.sliderFill)
            love.graphics.rectangle("fill", track.x, track.y, math.floor(track.w * t + 0.5), track.h)

            local knob = GTheme.sliderKnobs.normal
            if item.disabled then
                knob = GTheme.sliderKnobs.disabled
            elseif state.focused then
                knob = GTheme.sliderKnobs.hover
            end
            local knobX = track.x + math.floor(track.w * t + 0.5) - math.floor(knob:getWidth() / 2)
            local knobY = placed.y + math.floor((placed.h - knob:getHeight()) / 2)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(knob, knobX, knobY)
        end,
    },

    choice = {
        focusable = function(item)
            return not item.disabled
        end,
        height = function()
            return ROW_HEIGHT
        end,
        minWidth = function(item)
            local choice = item --[[@as MenuChoice]]
            local arrowW = GTheme.arrows.left.normal:getWidth()
            local controlW = arrowW * 2 + choiceValueWidth(choice) - GTheme.metrics.arrowRightOffsetX
            return GTheme.fonts.body:getWidth(choice.label) + ROW_CONTROL_GAP + controlW
        end,
        layout = function(item, placed)
            local choice = item --[[@as MenuChoice]]
            local rowRight = placed.x + placed.w
            local arrowW, arrowH = GTheme.arrows.left.normal:getDimensions()
            local arrowY = placed.y + math.floor((placed.h - arrowH) / 2)
            local valueW = choiceValueWidth(choice)
            placed.right = {
                x = rowRight - arrowW + GTheme.metrics.arrowRightOffsetX,
                y = arrowY,
                w = arrowW,
                h = arrowH,
            }
            placed.value = { x = placed.right.x - valueW, y = placed.y, w = valueW, h = placed.h }
            placed.left = { x = placed.value.x - arrowW, y = arrowY, w = arrowW, h = arrowH }
        end,
        adjust = function(item, delta)
            adjustChoice(item --[[@as MenuChoice]], delta)
        end,
        activate = function(item)
            adjustChoice(item --[[@as MenuChoice]], 1)
        end,
        pointerPressed = function(placed, mouseX, mouseY)
            local delta = widgets.contains(placed.left, mouseX, mouseY) and -1 or 1
            adjustChoice(placed.item --[[@as MenuChoice]], delta)
        end,
        draw = function(placed, state)
            local item = placed.item --[[@as MenuChoice]]
            drawRowLabel(placed, state.focused)

            local arrowState = (not item.disabled and state.focused) and "hover" or "normal"
            if item.disabled then
                love.graphics.setColor(GTheme.colors.textDisabled)
            else
                love.graphics.setColor(1, 1, 1, 1)
            end
            love.graphics.draw(GTheme.arrows.left[arrowState], placed.left.x, placed.left.y)
            love.graphics.draw(GTheme.arrows.right[arrowState], placed.right.x, placed.right.y)

            local font = GTheme.fonts.body
            local text = item.options[item.get()] or ""
            widgets.printShadowed(
                text,
                widgets.centeredX(font, text, placed.value.x, placed.value.w),
                widgets.capsCenteredY(font, placed.value.y, placed.value.h),
                rowTextColor(item.disabled, state.focused)
            )
        end,
    },

    info = {
        focusable = function()
            return false
        end,
        height = function()
            return INFO_ROW_HEIGHT
        end,
        minWidth = function(item)
            local info = item --[[@as MenuInfo]]
            local font = GTheme.fonts.body
            return font:getWidth(info.label) + ROW_CONTROL_GAP + font:getWidth(info.value)
        end,
        draw = function(placed)
            local item = placed.item --[[@as MenuInfo]]
            local font = GTheme.fonts.body
            local y = widgets.capsCenteredY(font, placed.y, placed.h)
            love.graphics.setFont(font)
            widgets.printShadowed(item.label, placed.x, y, GTheme.colors.text)
            widgets.printShadowed(
                item.value,
                placed.x + placed.w - font:getWidth(item.value),
                y,
                GTheme.colors.textFocused
            )
        end,
    },
}

---Return the handler for a widget item.
---@param item MenuItem
---@return WidgetHandler
function widgets.getHandler(item)
    return assert(widgets.TYPES[item.kind], "Unknown widget kind: " .. tostring(item.kind))
end

---Return whether an item can receive focus or pointer interaction.
---@param item MenuItem
---@return boolean
function widgets.isFocusable(item)
    return widgets.getHandler(item).focusable(item)
end

return widgets
