-- Dedicated module for defining the UI theme elements.
---@alias ThemeColor [number, number, number, number]

---@class ThemePanels
---@field outer NineSlice
---@field inner NineSlice

---@class ThemeButtons
---@field normal NineSlice
---@field hover NineSlice
---@field pressed NineSlice Drawn one pixel lower, so the face sinks when pressed.
---@field disabled NineSlice

---@class ThemeSliderKnobs
---@field normal love.Image
---@field hover love.Image
---@field disabled love.Image

---@class ThemeArrow
---@field normal love.Image
---@field hover love.Image

---@class ThemeArrows
---@field left ThemeArrow
---@field right ThemeArrow

---@class ThemeMetrics
---@field buttonFaceTop integer Pixels of top border/highlight above the button text face.
---@field buttonFaceBottom integer Pixels of bottom lip/shadow below the button text face.
---@field buttonPressedOffsetY integer Vertical shift of button label while pressed.
---@field arrowRightOffsetX integer Rightward nudge compensating for transparent sprite padding.

---@class ThemeFonts
---@field title love.Font
---@field body love.Font
---@field dialogue love.Font
---@field small love.Font

---@class ThemeColors
---@field text ThemeColor
---@field textFocused ThemeColor
---@field textDisabled ThemeColor
---@field textShadow ThemeColor
---@field buttonText ThemeColor
---@field buttonTextDisabled ThemeColor
---@field backdrop ThemeColor
---@field sliderTrack ThemeColor
---@field sliderTrackOutline ThemeColor
---@field sliderFill ThemeColor
---@field sliderFillDisabled ThemeColor
---@field meleeSwing ThemeColor
---@field editorAccent ThemeColor
---@field instrumentInk ThemeColor
---@field instrumentFace ThemeColor
---@field instrumentEdge ThemeColor
---@field instrumentGlow ThemeColor
---@field instrumentGold ThemeColor
---@field instrumentOn ThemeColor
---@field instrumentWarning ThemeColor
---@field instrumentShade ThemeColor

---@class theme
---@field panels ThemePanels
---@field buttons ThemeButtons
---@field sliderKnobs ThemeSliderKnobs
---@field arrows ThemeArrows
---@field metrics ThemeMetrics
---@field fonts ThemeFonts
---@field colors ThemeColors
local theme = {}

---Build a color from 0-255 RGB bytes and an optional 0-1 alpha.
---@param r integer
---@param g integer
---@param b integer
---@param a? number
---@return ThemeColor
local function rgb(r, g, b, a)
    return { r / 255, g / 255, b / 255, a or 1 }
end

---@type ThemePanels
theme.panels = {
    outer = NineSlice.new(GArt["ui-panel"], 6, 5, 6, 5),
    inner = NineSlice.new(GArt["ui-panel-interior"], 5, 5, 5, 5),
}

-- 3px top keeps the highlight row (and the pressed variant's 1px drop) out of the stretched middle
---@type ThemeButtons
theme.buttons = {
    normal = NineSlice.new(GArt["ui-button"], 3, 3, 3, 2),
    hover = NineSlice.new(GArt["ui-button-hover"], 3, 3, 3, 2),
    pressed = NineSlice.new(GArt["ui-button-pressed"], 3, 3, 3, 2),
    disabled = NineSlice.new(GArt["ui-button-disabled"], 3, 3, 3, 2),
}

---@type ThemeSliderKnobs
theme.sliderKnobs = {
    normal = GArt["ui-slider"],
    hover = GArt["ui-slider-hover"],
    disabled = GArt["ui-slider-disabled"],
}

---@type ThemeArrows
theme.arrows = {
    left = { normal = GArt["ui-arrow-left"], hover = GArt["ui-arrow-left-hover"] },
    right = { normal = GArt["ui-arrow-right"], hover = GArt["ui-arrow-right-hover"] },
}

---@type ThemeMetrics
theme.metrics = {
    buttonFaceTop = 2,
    buttonFaceBottom = 2,
    buttonPressedOffsetY = 1,
    arrowRightOffsetX = 2,
}

---@type ThemeFonts
theme.fonts = {
    title = Fonts.get("title"),
    body = Fonts.get("body"),
    dialogue = Fonts.get("dialogue"),
    small = Fonts.get("small"),
}

---Refresh theme font handles whenever `Fonts.rebuild()` runs on window resize.
---@return nil
function theme.syncFonts()
    theme.fonts.title = Fonts.get("title")
    theme.fonts.body = Fonts.get("body")
    theme.fonts.dialogue = Fonts.get("dialogue")
    theme.fonts.small = Fonts.get("small")
end

Fonts.onRebuild(theme.syncFonts)

-- UI colors come from the Apollo palette (art/apollo.gpl), like the theme art
---@type ThemeColors
theme.colors = {
    text = rgb(231, 213, 179), -- #e7d5b3
    textFocused = rgb(235, 237, 233), -- #ebede9
    textDisabled = rgb(129, 151, 150), -- #819796
    textShadow = rgb(21, 29, 40), -- #151d28
    buttonText = rgb(21, 29, 40), -- #151d28
    buttonTextDisabled = rgb(57, 74, 80), -- #394a50
    backdrop = rgb(21, 29, 40, 0.6), -- #151d28
    sliderTrack = rgb(57, 74, 80), -- #394a50
    sliderTrackOutline = rgb(21, 29, 40), -- #151d28
    sliderFill = rgb(232, 193, 112), -- #e8c170
    sliderFillDisabled = rgb(87, 114, 119), -- #577277
    meleeSwing = rgb(232, 193, 112), -- #e8c170
    editorAccent = rgb(232, 193, 112), -- #e8c170
    instrumentInk = rgb(16, 20, 31), -- #10141f
    instrumentFace = rgb(37, 58, 94), -- #253a5e
    instrumentEdge = rgb(87, 114, 119), -- #577277
    instrumentGlow = rgb(164, 221, 219), -- #a4dddb
    instrumentGold = rgb(232, 193, 112), -- #e8c170
    instrumentOn = rgb(168, 202, 88), -- #a8ca58
    instrumentWarning = rgb(207, 87, 60), -- #cf573c
    instrumentShade = rgb(16, 20, 31, 0.88), -- #10141f
}

-- TODO: consider refactoring to factory `theme.new(art, fonts)` to reduce global coupling
-- and/or support multiple themes.
return theme
