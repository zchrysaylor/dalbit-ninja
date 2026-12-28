---Reusable UI widgets and text layout helpers for pixel-scaled menus.
---Adding a new widget kind only requires registering one entry in `widgets.TYPES`.

local ROW_HEIGHT = 16
local TEXT_ROW_HEIGHT = 10
local BUTTON_HEIGHT = 14
local BUTTON_PADDING_X = 8
local ROW_CONTROL_GAP = 10
local SLIDER_TRACK_WIDTH = 40
local SLIDER_TRACK_HEIGHT = 4
-- Match the slider's 44px outer bar (40 + 2px inset each side) to `< value >` (9x9 arrow sprites with 7px visible width).
local CHOICE_VALUE_MIN_WIDTH = 28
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
---@field value string|fun(): string A function is read on every layout and draw.

---Compact selectable row showing an action's current control.
---@class MenuBinding
---@field kind "binding"
---@field label string
---@field value fun(): string Read on every layout and draw.
---@field onSelect fun()
---@field disabled? boolean

---@alias MenuItem MenuButton|MenuSlider|MenuChoice|MenuInfo|MenuBinding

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
---@field knob? { x0: number, travel: number } Slider knob center start and travel span.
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
---@field focusable fun(item: MenuItem): boolean Whether the row can receive keyboard focus or pointer input.
---@field height fun(item: MenuItem): integer Row height in UI pixels.
---@field minWidth fun(item: MenuItem): number Minimum row width required to fit its content.
---@field layout? fun(item: MenuItem, placed: MenuItemLayout) Optional hook to compute sub-element rects on `placed`.
---@field draw fun(placed: MenuItemLayout, state: WidgetDrawState) Draw the row using its computed layout.
---@field adjust? fun(item: MenuItem, delta: integer) Optional handler for left/right value adjustments.
---@field activate? fun(item: MenuItem, menu: MenuView) Optional handler for confirm/click activation.
---@field pointerPressed? WidgetPointerPressFn Optional handler for primary pointer press on the row.
---@field pointerDrag? fun(placed: MenuItemLayout, mouseX: number) Optional handler for dragging while held.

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

---Return the text color for a menu row based on disabled and focus state.
---@param disabled? boolean
---@param isFocused boolean
---@return ThemeColor
local function rowTextColor(disabled, isFocused)
    local P = GTheme.paper
    if disabled then
        return P.colors.textDisabled
    elseif isFocused then
        return P.colors.textFocused
    end
    return P.colors.text
end

---Highlight a focused row: a warm glow behind it and a left accent rule.
---@param placed MenuItemLayout
---@return nil
local function drawFocusIndicator(placed)
    local P = GTheme.paper
    love.graphics.setColor(P.colors.focusGlow)
    love.graphics.rectangle("fill", placed.x - 2, placed.y, placed.w + 4, placed.h)
    love.graphics.setColor(P.colors.focusRule)
    love.graphics.rectangle("fill", placed.x - 2, placed.y, 1, placed.h)
end

---Draw a row's left-aligned label at 1:1 native screen pixels.
---@param placed MenuItemLayout
---@param isFocused boolean
---@return nil
local function drawRowLabel(placed, isFocused)
    Fonts.print("body", placed.item.label, placed.x, placed.y, {
        height = placed.h,
        valign = "middle",
        color = rowTextColor(placed.item.disabled, isFocused),
    })
end

---Return the current text of an info or binding row.
---@param item MenuInfo|MenuBinding
---@return string
local function rowValue(item)
    local value = item.value
    if type(value) == "function" then
        return value()
    end
    return value
end

---Return the width of a row holding only a label and a text value, in UI pixels.
---@param item MenuInfo|MenuBinding
---@return number
local function textRowWidth(item)
    local scale = View.getUiScale()
    return math.ceil(Fonts.measureWidth("body", item.label, scale))
        + ROW_CONTROL_GAP
        + math.ceil(Fonts.measureWidth("body", rowValue(item), scale))
end

---Draw a row's right-aligned text value.
---@param placed MenuItemLayout
---@param color ThemeColor
---@return nil
local function drawRowValue(placed, color)
    Fonts.print("body", rowValue(placed.item --[[@as MenuInfo|MenuBinding]]), placed.x, placed.y, {
        width = placed.w,
        height = placed.h,
        align = "right",
        valign = "middle",
        color = color,
    })
end

---Return the width needed to display the widest option of a choice item, in UI pixels.
---@param item MenuChoice
---@return number
local function choiceValueWidth(item)
    local scale = View.getUiScale()
    local widest = 0
    for _, option in ipairs(item.options) do
        widest = math.max(widest, Fonts.measureWidth("body", option, scale))
    end
    return math.max(CHOICE_VALUE_MIN_WIDTH, math.ceil(widest) + CHOICE_VALUE_PADDING_X)
end

---Set a dragged slider's value from the mouse's x over its track.
---@param placed MenuItemLayout
---@param mouseX number
---@return nil
local function setSliderFromMouse(placed, mouseX)
    local item = placed.item --[[@as MenuSlider]]
    if item.steps <= 0 or placed.knob.travel <= 0 then
        return
    end
    local t = (mouseX - placed.knob.x0) / placed.knob.travel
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
            return math.ceil(Fonts.measureWidth("body", item.label, View.getUiScale())) + BUTTON_PADDING_X * 2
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
            local P = GTheme.paper
            local metrics = P.metrics
            local skin = P.buttons.normal
            local textColor = P.colors.buttonText
            local textOffsetY = 0
            if item.disabled then
                skin = P.buttons.disabled
                textColor = P.colors.buttonTextDisabled
            elseif state.pressed then
                skin = P.buttons.pressed
                textOffsetY = metrics.buttonPressedOffsetY
            elseif state.focused then
                skin = P.buttons.hover
            end

            love.graphics.setColor(1, 1, 1, 1)
            skin:draw(placed.x, placed.y, placed.w, placed.h)

            local faceH = placed.h - metrics.buttonFaceTop - metrics.buttonFaceBottom
            Fonts.print("body", item.label, placed.x, placed.y + metrics.buttonFaceTop + textOffsetY, {
                width = placed.w,
                height = faceH,
                align = "center",
                valign = "middle",
                color = textColor,
            })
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
            local inset = GTheme.paper.metrics.sliderBarInset
            return math.ceil(Fonts.measureWidth("body", item.label, View.getUiScale()))
                + ROW_CONTROL_GAP
                + SLIDER_TRACK_WIDTH
                + inset * 2
        end,
        layout = function(item, placed)
            local P = GTheme.paper
            local rowRight = placed.x + placed.w
            local inset = P.metrics.sliderBarInset
            -- align the outer slider bar flush with the row's right edge and the choice pickers below it
            placed.track = {
                x = rowRight - inset - SLIDER_TRACK_WIDTH,
                y = placed.y + math.floor((placed.h - SLIDER_TRACK_HEIGHT) / 2),
                w = SLIDER_TRACK_WIDTH,
                h = SLIDER_TRACK_HEIGHT,
            }
            local barLeft = placed.track.x - inset
            local barW = placed.track.w + inset * 2
            local knobW = P.slider.knobs.normal:getWidth()
            placed.knob = {
                x0 = barLeft + math.floor(knobW / 2),
                travel = barW - knobW,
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
            local P = GTheme.paper
            local track = placed.track
            local t = item.steps > 0 and (item.get() / item.steps) or 0

            if state.focused and not item.disabled then
                drawFocusIndicator(placed)
            end
            drawRowLabel(placed, state.focused)

            local inset = P.metrics.sliderBarInset
            local barLeft = track.x - inset
            local barW = track.w + inset * 2
            love.graphics.setColor(1, 1, 1, 1)
            P.slider.bar:draw(barLeft, track.y - inset, barW, track.h + inset * 2)

            local knob = P.slider.knobs.normal
            if item.disabled then
                knob = P.slider.knobs.disabled
            elseif state.focused then
                knob = P.slider.knobs.hover
            end
            local knobW = knob:getWidth()
            local knobCenter = placed.knob.x0 + math.floor(placed.knob.travel * t + 0.5)
            local knobX = knobCenter - math.floor(knobW / 2)
            local knobY = placed.y + math.floor((placed.h - knob:getHeight()) / 2)
            local fillW = t <= 0 and 0 or (t >= 1 and track.w or math.max(2, math.min(track.w, knobCenter - track.x)))
            if fillW > 0 then
                if item.disabled then
                    love.graphics.setColor(P.colors.sliderFillDisabled)
                    love.graphics.rectangle("fill", track.x, track.y, fillW, track.h)
                else
                    love.graphics.setColor(1, 1, 1, 1)
                    P.slider.fill:draw(track.x, track.y, fillW, track.h)
                end
            end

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
            local P = GTheme.paper
            local arrowW = P.arrows.left.normal:getWidth()
            local controlW = arrowW * 2 + choiceValueWidth(choice) - P.metrics.arrowRightOffsetX
            return math.ceil(Fonts.measureWidth("body", choice.label, View.getUiScale())) + ROW_CONTROL_GAP + controlW
        end,
        layout = function(item, placed)
            local choice = item --[[@as MenuChoice]]
            local P = GTheme.paper
            local rowRight = placed.x + placed.w
            local arrowW, arrowH = P.arrows.left.normal:getDimensions()
            local arrowY = placed.y + math.floor((placed.h - arrowH) / 2)
            local valueW = choiceValueWidth(choice)
            placed.right = {
                x = rowRight - arrowW + P.metrics.arrowRightOffsetX,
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
        pointerPressed = function(placed, mouseX, mouseY, menu)
            local delta = widgets.contains(placed.left, mouseX, mouseY) and -1 or 1
            menu:adjust(placed.item, delta)
        end,
        draw = function(placed, state)
            local item = placed.item --[[@as MenuChoice]]
            local P = GTheme.paper
            if state.focused and not item.disabled then
                drawFocusIndicator(placed)
            end
            drawRowLabel(placed, state.focused)

            local arrowState = (not item.disabled and state.focused) and "hover" or "normal"
            if item.disabled then
                -- fade rather than tint, so the arrows' ink stays the same hue
                love.graphics.setColor(1, 1, 1, 0.45)
            else
                love.graphics.setColor(1, 1, 1, 1)
            end
            love.graphics.draw(P.arrows.left[arrowState], placed.left.x, placed.left.y)
            love.graphics.draw(P.arrows.right[arrowState], placed.right.x, placed.right.y)

            local text = item.options[item.get()] or ""
            Fonts.print("body", text, placed.value.x, placed.value.y, {
                width = placed.value.w,
                height = placed.value.h,
                align = "center",
                valign = "middle",
                color = rowTextColor(item.disabled, state.focused),
            })
        end,
    },

    info = {
        focusable = function()
            return false
        end,
        height = function()
            return TEXT_ROW_HEIGHT
        end,
        minWidth = function(item)
            return textRowWidth(item --[[@as MenuInfo]])
        end,
        draw = function(placed)
            drawRowLabel(placed, false)
            drawRowValue(placed, GTheme.paper.colors.textFocused)
        end,
    },

    binding = {
        focusable = function(item)
            return not item.disabled
        end,
        height = function()
            return TEXT_ROW_HEIGHT
        end,
        minWidth = function(item)
            return textRowWidth(item --[[@as MenuBinding]])
        end,
        activate = function(item)
            local binding = item --[[@as MenuBinding]]
            binding.onSelect()
        end,
        pointerPressed = function(placed)
            return { pressed = placed.item }
        end,
        draw = function(placed, state)
            local item = placed.item --[[@as MenuBinding]]
            if state.focused and not item.disabled then
                drawFocusIndicator(placed)
            end
            drawRowLabel(placed, state.focused)
            drawRowValue(placed, rowTextColor(item.disabled, state.focused))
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
