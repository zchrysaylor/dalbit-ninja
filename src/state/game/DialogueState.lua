local BaseState = require("src.state.BaseState")

local PANEL_MAX_WIDTH = 200
local PANEL_MIN_WIDTH = 96
local PANEL_MARGIN_X = 16
local PANEL_BOTTOM_MARGIN = 10
local PANEL_PAD_X = 10
local PANEL_PAD_TOP = 9
local PANEL_PAD_BOTTOM = 7
local CONTENT_GAP = 4
local PORTRAIT_SIZE = 32
local PORTRAIT_GAP = 6
local PANEL_INNER_INSET = 6
local BANNER_FACE_TOP = 1
local BANNER_FACE_HEIGHT = 13

---Stacked dialogue overlay. `GStateStack` draws the live world below it while pausing
---`PlayState` updates, and this state handles UI-context input for advancing pages.
---@class DialogueState : BaseState
---@field inputContext InputContext
---@field dialogue Dialogue Dialogue controller driving pages and typewriter reveal.
---@field onClose? fun() Called once when the state exits for any reason.
---@field panelWidth number
---@field hasPortrait boolean
---@field closing boolean
---@field exiting boolean
---@field exited boolean
local DialogueState = {}
DialogueState.__index = DialogueState
setmetatable(DialogueState, { __index = BaseState })

---@type string
DialogueState.STATE_NAME = "dialogue"

---Return whether any page in the prepared dialogue has a drawable portrait.
---@return boolean
local function hasDrawablePortrait(self)
    for _, page in ipairs(self.dialogue.pages) do
        if page.portrait and GArt[page.portrait] then
            return true
        end
    end
    return false
end

---Recompute the responsive panel width and logical wrap width for the current viewport.
---@return number scale
---@return number uiWidth
---@return number uiHeight
function DialogueState:syncLayout()
    local scale = View.getUiScale()
    local uiWidth = math.floor(View.getWidth() / scale)
    local uiHeight = math.floor(View.getHeight() / scale)
    local panelWidth = math.max(PANEL_MIN_WIDTH, math.min(uiWidth - PANEL_MARGIN_X, PANEL_MAX_WIDTH))
    local hasPortrait = hasDrawablePortrait(self)
    local portraitWidth = hasPortrait and (PORTRAIT_SIZE + PORTRAIT_GAP) or 0
    local boxWidth = math.max(40, panelWidth - PANEL_PAD_X * 2 - portraitWidth)
    self.panelWidth = panelWidth
    self.hasPortrait = hasPortrait
    self.dialogue:setBoxWidth(boxWidth, scale)
    return scale, uiWidth, uiHeight
end

---Close the dialogue state by popping it if it is still on top of the stack.
---@return nil
function DialogueState:close()
    if self.closing or self.exiting then
        return
    end
    if GStateStack:peek() == self then
        self.closing = true
        GStateStack:pop()
    end
end

---Begin displaying the prepared dialogue pages.
---@param opts? table Optional options when `pages` were not supplied to the constructor.
---@return nil
function DialogueState:enterState(opts)
    if opts and opts.pages and #self.dialogue.pages == 0 then
        if opts.onClose ~= nil then
            self.onClose = opts.onClose
        end
        self.dialogue:prepare(opts.pages, {
            boxWidth = opts.boxWidth or self.dialogue.boxWidth,
            speaker = opts.speaker,
            portrait = opts.portrait,
            speed = opts.speed,
            onComplete = function()
                self:close()
            end,
        })
    end

    self:syncLayout()
    if not self.dialogue:start() then
        self:close()
    end
end

---Stop any remaining dialogue and invoke `onClose` once.
---@return nil
function DialogueState:exitState()
    if self.exited then
        return
    end
    self.exiting = true
    self.dialogue:stop()
    self.exited = true
    self.exiting = false

    local callback = self.onClose
    self.onClose = nil
    if callback then
        callback()
    end
end

---Advance the dialogue on confirm/interact; back completes the reveal or skips the dialogue.
---@param action InputAction
---@param phase InputPhase
---@return nil
function DialogueState:handleInput(action, phase)
    if phase ~= Input.PHASE.PRESSED then
        return
    end

    if action == Input.ACTION.CONFIRM or action == Input.ACTION.INTERACT then
        self.dialogue:advance()
    elseif action == Input.ACTION.BACK then
        if not self.dialogue:isShowing() then
            return
        end
        if self.dialogue:isRevealed() then
            self.dialogue:skip()
        else
            self.dialogue:finishReveal()
        end
    end
end

---Advance the typewriter reveal while open.
---@param dt number Delta time in seconds.
---@return nil
function DialogueState:update(dt)
    self.dialogue:update(dt)
end

---Draw the dimmed backdrop and bottom-center paper dialogue box.
---@return nil
function DialogueState:draw()
    local page = self.dialogue:currentPage()
    if not page then
        return
    end

    local scale, uiWidth, uiHeight = self:syncLayout()
    local lines = self.dialogue:getLines()
    local visibleLines = self.dialogue:getVisibleLines()
    local lineHeight = Fonts.measureHeight("dialogue", scale)
    local hintText = Input.resolvePrompts("{{input:confirm}}")
    local hintHeight = Fonts.measureHeight("small", scale)
    local lineCount = math.max(1, #lines)
    local contentHeight = lineCount * lineHeight
    if self.hasPortrait and PORTRAIT_SIZE > contentHeight then
        contentHeight = PORTRAIT_SIZE
    end

    local panelWidth = self.panelWidth
    local panelHeight = PANEL_PAD_TOP + contentHeight + CONTENT_GAP + hintHeight + PANEL_PAD_BOTTOM
    local panelX = math.floor((uiWidth - panelWidth) / 2)
    local panelY = math.max(4, uiHeight - PANEL_BOTTOM_MARGIN - panelHeight)
    local portraitWidth = self.hasPortrait and (PORTRAIT_SIZE + PORTRAIT_GAP) or 0
    local textX = panelX + PANEL_PAD_X + portraitWidth
    local textY = panelY + PANEL_PAD_TOP

    Util.safeDraw(function()
        love.graphics.setColor(GTheme.colors.dialogueBg)
        love.graphics.rectangle("fill", 0, 0, View.getWidth(), View.getHeight())

        love.graphics.scale(scale)
        love.graphics.setColor(1, 1, 1, 1)

        local P = GTheme.paper
        P.panels.outer:draw(panelX, panelY, panelWidth, panelHeight)
        P.panels.inner:draw(
            panelX + PANEL_INNER_INSET,
            panelY + PANEL_INNER_INSET,
            panelWidth - PANEL_INNER_INSET * 2,
            panelHeight - PANEL_INNER_INSET * 2
        )

        love.graphics.setColor(GTheme.colors.dialogueBorder)
        love.graphics.setLineWidth(1)
        love.graphics.rectangle(
            "line",
            panelX + PANEL_INNER_INSET + 1,
            panelY + PANEL_INNER_INSET + 1,
            panelWidth - (PANEL_INNER_INSET + 1) * 2,
            panelHeight - (PANEL_INNER_INSET + 1) * 2
        )

        if page.portrait and GArt[page.portrait] then
            local img = GArt[page.portrait]
            local imageWidth, imageHeight = img:getDimensions()
            local fit = math.min(PORTRAIT_SIZE / imageWidth, PORTRAIT_SIZE / imageHeight)
            local portraitX = panelX + PANEL_PAD_X + PORTRAIT_SIZE / 2
            local portraitY = panelY + PANEL_PAD_TOP + (contentHeight - PORTRAIT_SIZE) / 2 + PORTRAIT_SIZE / 2
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, portraitX, portraitY, 0, fit, fit, imageWidth / 2, imageHeight / 2)
        end

        for i, line in ipairs(visibleLines) do
            Fonts.print("dialogue", line, textX, textY + (i - 1) * lineHeight, {
                color = GTheme.colors.dialogueText,
            })
        end

        local hintWidth = Fonts.measureWidth("small", hintText, scale)
        Fonts.print(
            "small",
            hintText,
            panelX + panelWidth - PANEL_PAD_X - hintWidth,
            panelY + panelHeight - PANEL_PAD_BOTTOM - hintHeight,
            { color = GTheme.colors.dialogueHint }
        )

        if page.speaker and page.speaker ~= "" then
            local bannerWidth =
                math.max(40, math.ceil(Fonts.measureWidth("body", page.speaker, scale)) + P.metrics.bannerPadX * 2)
            local bannerHeight = P.metrics.bannerHeight
            local bannerX = panelX + PANEL_PAD_X
            local bannerY = math.max(0, panelY - bannerHeight + 4)
            love.graphics.setColor(1, 1, 1, 1)
            P.banner:draw(bannerX, bannerY, bannerWidth, bannerHeight)
            Fonts.print("body", page.speaker, bannerX, bannerY + BANNER_FACE_TOP, {
                width = bannerWidth,
                height = BANNER_FACE_HEIGHT,
                align = "center",
                valign = "middle",
                color = GTheme.colors.dialogueSpeaker,
            })
        end
    end)
end

---Create a new DialogueState.
---@param opts? { pages?: string|string[]|DialoguePage[]|DialoguePage, boxWidth?: number, speaker?: string, portrait?: string, speed?: number, onClose?: fun() }
---@return DialogueState
function DialogueState.new(opts)
    opts = opts or {}
    local self = BaseState.new(DialogueState)
    self.stateName = DialogueState.STATE_NAME
    self.inputContext = Input.CONTEXT.UI
    self.onClose = opts.onClose
    self.panelWidth = PANEL_MAX_WIDTH
    self.hasPortrait = false
    self.closing = false
    self.exiting = false
    self.exited = false
    self.dialogue = Dialogue.new({
        pages = opts.pages or {},
        boxWidth = opts.boxWidth,
        speaker = opts.speaker,
        portrait = opts.portrait,
        speed = opts.speed,
        onComplete = function()
            self:close()
        end,
    })
    return self
end

return DialogueState
