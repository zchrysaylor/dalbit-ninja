---Pure paginated dialogue controller with prompt-token resolution, scale-aware wrapping, and a
---typewriter reveal. Owns no rendering or input context so it can drive both `DialogueState`
---and inline cutscene dialogue.

local utf8 = require("utf8")

local DEFAULT_SPEED = 45
local DEFAULT_BOX_WIDTH = 180
local PUNCTUATION_PAUSE = 0.18
local COMMA_PAUSE = 0.09
local CHAR_PERIOD = 46
local CHAR_EXCLAMATION = 33
local CHAR_QUESTION = 63
local CHAR_COMMA = 44

---@class DialoguePage
---@field text string Raw text, which may contain `{{input:<action>}}` tokens.
---@field speaker? string Optional speaker nameplate.
---@field portrait? string Optional `GArt` key for a speaker portrait.
---@field speed number Typewriter reveal speed in characters per second.

---@class DialogueOpts
---@field pages? string|string[]|DialoguePage[]|DialoguePage Page content.
---@field boxWidth? number Wrap width in logical UI pixels.
---@field wrapScale? number Optional font scale override for wrapping (defaults to `Fonts.scale`).
---@field speaker? string Default speaker for pages without one.
---@field portrait? string Default portrait for pages without one.
---@field speed? number Default typewriter speed in characters per second.
---@field onComplete? fun() Invoked once when the dialogue stops or finishes.

---@class Dialogue
---@field pages DialoguePage[] Normalized pages.
---@field index integer Current 1-based page index, or 0 when not showing.
---@field speed number Current page reveal speed in characters per second.
---@field boxWidth number Wrap width in logical UI pixels.
---@field wrapScale? number Optional font scale override for wrapping.
---@field lines string[] Full wrapped lines for the current page.
---@field chars integer[] UTF-8 codepoints across the wrapped lines.
---@field revealed integer Number of characters revealed on the current page.
---@field charAccum number Fractional character progress toward the next reveal.
---@field pauseRemaining number Seconds left in the current punctuation pause.
---@field totalChars integer Total characters across the wrapped lines.
---@field resolvedText? string Current page text after prompt-token resolution.
---@field showing boolean Whether a dialogue is currently active.
---@field onComplete? fun() Completion callback, invoked once and cleared.
local Dialogue = {}
Dialogue.__index = Dialogue

---Active showing dialogue instances, re-wrapped when `Fonts.rebuild` runs.
---@type table<Dialogue, boolean>
local activeDialogues = setmetatable({}, { __mode = "k" })

---Convert a UTF-8 string to its character count.
---@param text string
---@return integer
local function utf8Length(text)
    return utf8.len(text) or #text
end

---Return the first `count` UTF-8 characters of `text`.
---@param text string
---@param count integer
---@return string
local function utf8Prefix(text, count)
    if count <= 0 then
        return ""
    end
    local length = utf8Length(text)
    if count >= length then
        return text
    end
    local offset = utf8.offset(text, count + 1)
    if not offset then
        return text
    end
    return text:sub(1, offset - 1)
end

---Normalize one raw page entry into a `DialoguePage`.
---@param entry string|DialoguePage
---@param defaults DialogueOpts
---@return DialoguePage
local function normalizePage(entry, defaults)
    if type(entry) == "string" then
        return {
            text = entry,
            speaker = defaults.speaker,
            portrait = defaults.portrait,
            speed = defaults.speed or DEFAULT_SPEED,
        }
    end
    if type(entry) ~= "table" then
        error("Dialogue page must be a string or table")
    end
    return {
        text = entry.text or "",
        speaker = entry.speaker ~= nil and entry.speaker or defaults.speaker,
        portrait = entry.portrait ~= nil and entry.portrait or defaults.portrait,
        speed = entry.speed or defaults.speed or DEFAULT_SPEED,
    }
end

---Normalize string, string-array, page, or page-array input into a fresh page list.
---@param pages? string|string[]|DialoguePage[]|DialoguePage
---@param defaults? DialogueOpts
---@return DialoguePage[]
local function normalizePages(pages, defaults)
    defaults = defaults or {}
    local normalized = {}
    if type(pages) == "string" then
        normalized[1] = normalizePage(pages, defaults)
    elseif type(pages) == "table" then
        if type(pages.text) == "string" then
            normalized[1] = normalizePage(pages, defaults)
        else
            for i, entry in ipairs(pages) do
                normalized[i] = normalizePage(entry, defaults)
            end
        end
    elseif pages ~= nil then
        error("Dialogue pages must be a string or array")
    end
    return normalized
end

---Rebuild wrapped lines and character data from the current page's resolved text.
---@param self Dialogue
---@return nil
local function refreshLines(self)
    local page = self.pages[self.index]
    if not page then
        self.resolvedText = nil
        self.lines = {}
        self.chars = {}
        self.totalChars = 0
        return
    end

    local resolved = Input.resolvePrompts(page.text)
    self.resolvedText = resolved
    local _, lines = Fonts.wrap("dialogue", resolved, self.boxWidth, self.wrapScale)
    self.lines = lines

    local chars = {}
    for _, line in ipairs(lines) do
        for _, code in utf8.codes(line) do
            chars[#chars + 1] = code
        end
    end
    self.chars = chars
    self.totalChars = #chars
    if self.revealed > self.totalChars then
        self.revealed = self.totalChars
    end
end

---Load page `index` and reset the reveal for that page.
---@param self Dialogue
---@param index integer
---@return nil
local function loadPage(self, index)
    local page = self.pages[index]
    self.index = index
    self.speed = page and page.speed or DEFAULT_SPEED
    self.revealed = 0
    self.charAccum = 0
    self.pauseRemaining = 0
    refreshLines(self)
    if self.speed <= 0 then
        self:finishReveal()
    end
end

---Reset per-page reveal and wrapping state.
---@param self Dialogue
---@return nil
local function resetPageState(self)
    self.index = 0
    self.revealed = 0
    self.charAccum = 0
    self.pauseRemaining = 0
    self.speed = DEFAULT_SPEED
    self.lines = {}
    self.chars = {}
    self.totalChars = 0
    self.resolvedText = nil
    activeDialogues[self] = nil
end

---Re-wrap the current page after a font rebuild or box-width change.
---@return nil
function Dialogue:refreshLines()
    refreshLines(self)
end

---Normalize `pages` and reset playback. Does not start showing and does not invoke `onComplete`.
---@param pages? string|string[]|DialoguePage[]|DialoguePage
---@param opts? DialogueOpts
---@return nil
function Dialogue:prepare(pages, opts)
    opts = opts or {}
    if opts.boxWidth then
        self.boxWidth = opts.boxWidth
    end
    if opts.wrapScale ~= nil then
        self.wrapScale = opts.wrapScale
    end
    if opts.onComplete ~= nil then
        self.onComplete = opts.onComplete
    end

    self.showing = false
    resetPageState(self)
    self.pages = normalizePages(pages, opts)
end

---Change the wrap width in logical UI pixels (and optional wrap scale), re-wrapping while showing.
---@param width number
---@param wrapScale? number Optional font scale override matching the renderer's UI scale.
---@return nil
function Dialogue:setBoxWidth(width, wrapScale)
    if self.boxWidth == width and self.wrapScale == wrapScale then
        return
    end
    self.boxWidth = width
    self.wrapScale = wrapScale
    if self.showing then
        refreshLines(self)
    end
end

---Start showing the prepared pages, or prepare and start `pages` when provided.
---@param pages? string|string[]|DialoguePage[]|DialoguePage
---@param opts? DialogueOpts
---@return boolean started False when there are no pages to show.
function Dialogue:start(pages, opts)
    if pages ~= nil then
        self:prepare(pages, opts)
    elseif opts then
        if opts.boxWidth then
            self.boxWidth = opts.boxWidth
        end
        if opts.onComplete ~= nil then
            self.onComplete = opts.onComplete
        end
    end

    if #self.pages == 0 then
        return false
    end

    resetPageState(self)
    self.showing = true
    loadPage(self, 1)
    activeDialogues[self] = true
    return true
end

---Return whether a dialogue is currently showing.
---@return boolean
function Dialogue:isShowing()
    return self.showing
end

---Return the current page, or nil when not showing.
---@return DialoguePage?
function Dialogue:currentPage()
    if not self.showing then
        return nil
    end
    return self.pages[self.index]
end

---Return the current page's full wrapped lines.
---@return string[]
function Dialogue:getLines()
    return self.lines
end

---Return wrapped lines with only the typewriter-revealed prefix visible on the frontier line.
---@return string[]
function Dialogue:getVisibleLines()
    local visible = {}
    if not self.showing then
        return visible
    end

    local remaining = self.revealed
    for i, line in ipairs(self.lines) do
        local lineLength = utf8Length(line)
        if remaining <= 0 then
            visible[i] = ""
        elseif remaining >= lineLength then
            visible[i] = line
            remaining = remaining - lineLength
        else
            visible[i] = utf8Prefix(line, remaining)
            remaining = 0
        end
    end
    return visible
end

---Return whether the current page has fully revealed.
---@return boolean
function Dialogue:isRevealed()
    return self.showing and self.revealed >= self.totalChars
end

---Reveal the current page immediately.
---@return nil
function Dialogue:finishReveal()
    if not self.showing then
        return
    end
    self.revealed = self.totalChars
    self.charAccum = 0
    self.pauseRemaining = 0
end

---Advance playback: finish reveal, go to the next page, or stop when the last page is done.
---@return boolean advanced False when no dialogue is active.
function Dialogue:advance()
    if not self.showing then
        return false
    end
    if not self:isRevealed() then
        self:finishReveal()
        return true
    end
    if self.index < #self.pages then
        loadPage(self, self.index + 1)
        return true
    end
    self:stop()
    return true
end

---Stop playback immediately, reset all state, and invoke `onComplete` once if it was showing.
---@return nil
function Dialogue:stop()
    local wasShowing = self.showing
    local callback = self.onComplete
    self.onComplete = nil
    self.showing = false
    resetPageState(self)
    self.pages = {}
    if wasShowing and callback then
        callback()
    end
end

---Alias for `stop()` that ends the dialogue and runs its completion callback once.
---@return nil
function Dialogue:skip()
    self:stop()
end

---Advance the typewriter reveal, pausing briefly after sentence and comma punctuation.
---@param dt number Delta time in seconds.
---@return nil
function Dialogue:update(dt)
    if not self.showing or self.revealed >= self.totalChars then
        return
    end

    local remaining = dt
    local speed = self.speed > 0 and self.speed or DEFAULT_SPEED
    local charTime = 1 / speed

    while remaining > 0 and self.revealed < self.totalChars do
        if self.pauseRemaining > 0 then
            local used = math.min(remaining, self.pauseRemaining)
            self.pauseRemaining = self.pauseRemaining - used
            remaining = remaining - used
            if self.pauseRemaining > 0 then
                return
            end
        else
            local needed = charTime - self.charAccum
            if remaining < needed then
                self.charAccum = self.charAccum + remaining
                return
            end
            remaining = remaining - needed
            self.charAccum = 0
            self.revealed = self.revealed + 1

            local code = self.chars[self.revealed]
            if code == CHAR_PERIOD or code == CHAR_EXCLAMATION or code == CHAR_QUESTION then
                self.pauseRemaining = PUNCTUATION_PAUSE
            elseif code == CHAR_COMMA then
                self.pauseRemaining = COMMA_PAUSE
            end
        end
    end

    if self.revealed >= self.totalChars then
        self.pauseRemaining = 0
        self.charAccum = 0
    end
end

---Rebuild wrapped dialogue lines whenever fonts are rebuilt for a new window scale.
Fonts.onRebuild(function()
    for dialogue in pairs(activeDialogues) do
        dialogue:refreshLines()
    end
end)

---Create a new dialogue controller.
---@param opts? DialogueOpts
---@return Dialogue
function Dialogue.new(opts)
    local self = setmetatable({}, Dialogue)
    self.pages = {}
    self.index = 0
    self.speed = DEFAULT_SPEED
    self.boxWidth = DEFAULT_BOX_WIDTH
    self.wrapScale = nil
    self.lines = {}
    self.chars = {}
    self.totalChars = 0
    self.revealed = 0
    self.charAccum = 0
    self.pauseRemaining = 0
    self.resolvedText = nil
    self.showing = false
    self.onComplete = nil

    if opts then
        self:prepare(opts.pages or {}, opts)
    end
    return self
end

return Dialogue
