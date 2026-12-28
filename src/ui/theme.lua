---Dedicated module for defining the UI theme elements: the parchment `paper` menu theme
---and the luminous `hologram` Hanok instrument theme.
---@alias ThemeColor [number, number, number, number]

---@class PaperPanels
---@field outer NineSlice
---@field inner NineSlice

---@class PaperButtons
---@field normal NineSlice
---@field hover NineSlice
---@field pressed NineSlice Drawn one pixel lower, so the face sinks when pressed.
---@field disabled NineSlice

---@class PaperSliderKnobs
---@field normal love.Image
---@field hover love.Image
---@field disabled love.Image

---@class PaperSlider
---@field bar NineSlice Recessed track behind the fill.
---@field fill NineSlice Value fill drawn inside the bar.
---@field knobs PaperSliderKnobs

---@class PaperArrow
---@field normal love.Image
---@field hover love.Image

---@class PaperArrows
---@field left PaperArrow
---@field right PaperArrow

---@class PaperMetrics
---@field buttonFaceTop integer Pixels of top border/highlight above the button text face.
---@field buttonFaceBottom integer Pixels of bottom lip/shadow below the button text face.
---@field buttonPressedOffsetY integer Vertical shift of button label while pressed.
---@field arrowRightOffsetX integer Rightward nudge compensating for transparent sprite padding.
---@field sliderBarInset integer Pixels between the slider bar edge and its fill.
---@field bannerHeight integer Height of the title banner in pixels.
---@field bannerPadX integer Horizontal padding between banner ends and the title text.

---@class PaperColors
---@field text ThemeColor
---@field textFocused ThemeColor
---@field textDisabled ThemeColor
---@field textShadow ThemeColor
---@field title ThemeColor
---@field buttonText ThemeColor
---@field buttonTextDisabled ThemeColor
---@field sliderFillDisabled ThemeColor
---@field focusGlow ThemeColor
---@field focusRule ThemeColor

---@class PaperTheme
---@field panels PaperPanels
---@field banner NineSlice
---@field buttons PaperButtons
---@field slider PaperSlider
---@field arrows PaperArrows
---@field metrics PaperMetrics
---@field colors PaperColors

---@class HologramSlots
---@field normal NineSlice
---@field selected NineSlice
---@field pressed NineSlice

---@class HologramTabs
---@field normal NineSlice
---@field selected NineSlice

---@class HologramFillbar
---@field track NineSlice
---@field fill NineSlice

---@class HologramIcons
---@field close love.Image
---@field arrowLeft love.Image
---@field arrowRight love.Image

---@class HologramColors
---@field text ThemeColor
---@field textFocused ThemeColor
---@field textMuted ThemeColor
---@field ink ThemeColor
---@field edge ThemeColor
---@field gold ThemeColor
---@field on ThemeColor
---@field warning ThemeColor
---@field backdrop ThemeColor

---@class HologramTheme
---@field panel NineSlice
---@field panelInner NineSlice
---@field slot HologramSlots
---@field tab HologramTabs
---@field tag NineSlice
---@field fillbar HologramFillbar
---@field reticle NineSlice Corner-bracket focus frame.
---@field icons HologramIcons
---@field colors HologramColors

---@class ThemeColors
---@field text ThemeColor
---@field textFocused ThemeColor
---@field textShadow ThemeColor
---@field backdrop ThemeColor
---@field meleeSwing ThemeColor
---@field editorAccent ThemeColor
---@field paperText ThemeColor
---@field paperTextFocused ThemeColor
---@field paperTextDisabled ThemeColor
---@field paperTextShadow ThemeColor
---@field paperTitle ThemeColor
---@field paperButtonText ThemeColor
---@field paperButtonTextDisabled ThemeColor
---@field paperSliderFillDisabled ThemeColor
---@field paperFocusGlow ThemeColor
---@field paperFocusRule ThemeColor
---@field hologramText ThemeColor
---@field hologramTextFocused ThemeColor
---@field hologramTextMuted ThemeColor
---@field hologramInk ThemeColor
---@field hologramEdge ThemeColor
---@field hologramGold ThemeColor
---@field hologramOn ThemeColor
---@field hologramWarning ThemeColor
---@field hologramBackdrop ThemeColor
---@field promptBg ThemeColor
---@field promptBorder ThemeColor
---@field promptText ThemeColor
---@field promptKey ThemeColor
---@field dialogueBg ThemeColor
---@field dialogueBorder ThemeColor
---@field dialogueSpeaker ThemeColor
---@field dialogueText ThemeColor
---@field dialogueHint ThemeColor

---@class theme
---@field paper PaperTheme
---@field hologram HologramTheme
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

---Build a NineSlice from a loaded `GArt` key.
---@param name string
---@param left integer
---@param right integer
---@param top integer
---@param bottom integer
---@return NineSlice
local function slice(name, left, right, top, bottom)
    return NineSlice.new(GArt[name], left, right, top, bottom)
end

-- UI colors come from the Joseon-Apollo palette (art/apollo-joseon-64.gpl), like the theme art
---@type ThemeColors
theme.colors = {
    -- shared dark-surface colors
    text = rgb(236, 218, 187), -- #ecdabb
    textFocused = rgb(235, 237, 233), -- #ebede9
    textShadow = rgb(21, 29, 40), -- #151d28
    backdrop = rgb(21, 29, 40, 0.6), -- #151d28
    meleeSwing = rgb(238, 219, 154), -- #eedb9a
    editorAccent = rgb(238, 219, 154), -- #eedb9a
    -- paper menus: dark ink on warm parchment
    paperText = rgb(77, 43, 50), -- #4d2b32
    paperTextFocused = rgb(52, 28, 39), -- #341c27
    paperTextDisabled = rgb(87, 114, 119), -- #577277
    paperTextShadow = rgb(235, 237, 233, 0.55), -- #ebede9
    paperTitle = rgb(52, 28, 39), -- #341c27
    paperButtonText = rgb(52, 28, 39), -- #341c27
    paperButtonTextDisabled = rgb(57, 74, 80), -- #394a50
    paperSliderFillDisabled = rgb(129, 151, 150), -- #819796
    paperFocusGlow = rgb(238, 219, 154, 0.35), -- #eedb9a
    paperFocusRule = rgb(160, 101, 73), -- #a06549
    -- hologram Hanok UI: luminous ice, cyan and gold on deep navy
    hologramText = rgb(164, 221, 219), -- #a4dddb
    hologramTextFocused = rgb(235, 237, 233), -- #ebede9
    hologramTextMuted = rgb(108, 192, 205), -- #6cc0cd
    hologramInk = rgb(16, 20, 31), -- #10141f
    hologramEdge = rgb(51, 154, 184), -- #339ab8
    hologramGold = rgb(238, 219, 154), -- #eedb9a
    hologramOn = rgb(159, 197, 111), -- #9fc56f
    hologramWarning = rgb(255, 163, 75), -- #ffa34b
    hologramBackdrop = rgb(16, 20, 31, 0.22), -- #10141f
    -- interaction prompt pill: warm paper text over deep ink, gold key accent
    promptBg = rgb(21, 29, 40, 0.88), -- #151d28
    promptBorder = rgb(238, 219, 154), -- #eedb9a
    promptText = rgb(235, 237, 233), -- #ebede9
    promptKey = rgb(238, 219, 154), -- #eedb9a
    -- dialogue box: dimmed world backdrop with dark ink on parchment panels
    dialogueBg = rgb(16, 20, 31, 0.35), -- #10141f
    dialogueBorder = rgb(160, 101, 73), -- #a06549
    dialogueSpeaker = rgb(86, 24, 50), -- #561832
    dialogueText = rgb(52, 28, 39), -- #341c27
    dialogueHint = rgb(134, 83, 78), -- #86534e
}

local c = theme.colors

---@type PaperTheme
theme.paper = {
    panels = {
        outer = slice("ui-paper-panel", 8, 8, 8, 8),
        inner = slice("ui-paper-panel-interior", 4, 4, 4, 4),
    },
    banner = slice("ui-paper-banner", 10, 10, 4, 4),
    -- 4px bottom keeps the lip (and the pressed variant's 1px drop) out of the stretched middle
    buttons = {
        normal = slice("ui-paper-button", 3, 3, 3, 4),
        hover = slice("ui-paper-button-hover", 3, 3, 3, 4),
        pressed = slice("ui-paper-button-pressed", 3, 3, 3, 4),
        disabled = slice("ui-paper-button-disabled", 3, 3, 3, 4),
    },
    slider = {
        bar = slice("ui-paper-slider-bar", 3, 3, 3, 3),
        fill = slice("ui-paper-slider-fill", 1, 1, 1, 1),
        knobs = {
            normal = GArt["ui-paper-slider"],
            hover = GArt["ui-paper-slider-hover"],
            disabled = GArt["ui-paper-slider-disabled"],
        },
    },
    arrows = {
        left = { normal = GArt["ui-paper-arrow-left"], hover = GArt["ui-paper-arrow-left-hover"] },
        right = { normal = GArt["ui-paper-arrow-right"], hover = GArt["ui-paper-arrow-right-hover"] },
    },
    metrics = {
        buttonFaceTop = 1,
        buttonFaceBottom = 4,
        buttonPressedOffsetY = 1,
        arrowRightOffsetX = 1,
        sliderBarInset = 2,
        bannerHeight = 18,
        bannerPadX = 14,
    },
    colors = {
        text = c.paperText,
        textFocused = c.paperTextFocused,
        textDisabled = c.paperTextDisabled,
        textShadow = c.paperTextShadow,
        title = c.paperTitle,
        buttonText = c.paperButtonText,
        buttonTextDisabled = c.paperButtonTextDisabled,
        sliderFillDisabled = c.paperSliderFillDisabled,
        focusGlow = c.paperFocusGlow,
        focusRule = c.paperFocusRule,
    },
}

---@type HologramTheme
theme.hologram = {
    panel = slice("ui-hologram-panel", 8, 8, 8, 8),
    panelInner = slice("ui-hologram-panel-inner", 4, 4, 4, 4),
    slot = {
        normal = slice("ui-hologram-slot", 4, 4, 4, 4),
        selected = slice("ui-hologram-slot-selected", 4, 4, 4, 4),
        pressed = slice("ui-hologram-slot-pressed", 4, 4, 4, 4),
    },
    tab = {
        normal = slice("ui-hologram-tab", 4, 4, 3, 3),
        selected = slice("ui-hologram-tab-selected", 4, 4, 3, 3),
    },
    tag = slice("ui-hologram-tag", 4, 4, 3, 3),
    fillbar = {
        track = slice("ui-hologram-fillbar-track", 2, 2, 1, 1),
        fill = slice("ui-hologram-fillbar-fill", 1, 1, 1, 1),
    },
    reticle = slice("ui-hologram-reticle", 8, 8, 8, 8),
    icons = {
        close = GArt["ui-hologram-close"],
        arrowLeft = GArt["ui-hologram-arrow-left"],
        arrowRight = GArt["ui-hologram-arrow-right"],
    },
    colors = {
        text = c.hologramText,
        textFocused = c.hologramTextFocused,
        textMuted = c.hologramTextMuted,
        ink = c.hologramInk,
        edge = c.hologramEdge,
        gold = c.hologramGold,
        on = c.hologramOn,
        warning = c.hologramWarning,
        backdrop = c.hologramBackdrop,
    },
}

return theme
