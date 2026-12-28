---World-space proximity callout markers with hysteresis radii, permanent dismissal persistence,
---fade/slide animation, and input-prompt token resolution.
---@class CalloutEntry
---@field marker MarkerSpec Normalized marker copy.
---@field key string Stable Save key (`uid`, or `x:y:apex` fallback).
---@field startRadius number
---@field exitRadius number
---@field wrapWidth number
---@field permanent boolean
---@field active boolean Whether the marker is currently within its hysteresis region.
---@field progress number Fade/slide progress `0..1` over `FADE_DURATION` seconds.
---@field shown boolean Whether the marker is currently visible (`active` or still fading out).
---@field consumed boolean True once a permanent marker has been activated this session.

---@class CalloutSystem
---@field entries CalloutEntry[] Normalized markers and their runtime state.
local CalloutSystem = {}
CalloutSystem.__index = CalloutSystem

local DEFAULT_START_RADIUS = 32
local DEFAULT_EXIT_RADIUS = 48
local DEFAULT_WRAP_WIDTH = 96
local MIN_HYSTERESIS = 4
local FADE_DURATION = 0.25
local SLIDE_DISTANCE = 4
local TEXT_OFFSET_Y = 8

---Return the stable persistent-state key for a marker.
---@param marker MarkerSpec
---@return string
local function markerKey(marker)
    if type(marker.uid) == "string" and marker.uid ~= "" then
        return marker.uid
    end
    return string.format("%s:%s:%s", tostring(marker.x), tostring(marker.y), tostring(marker.apex or 0))
end

---Validate and normalize a callout marker into a runtime `CalloutEntry`.
---@param marker MarkerSpec
---@return CalloutEntry
local function buildEntry(marker)
    assert(
        Util.isFiniteNumber(marker.x) and Util.isFiniteNumber(marker.y),
        "Callout marker requires finite numeric x and y"
    )
    assert(type(marker.text) == "string" and marker.text ~= "", "Callout marker requires non-empty text")

    local startRadius = marker.startRadius == nil and DEFAULT_START_RADIUS or marker.startRadius
    assert(
        Util.isFiniteNumber(startRadius) and startRadius >= 0,
        "Callout startRadius must be a non-negative finite number"
    )

    local exitRadius
    if marker.exitRadius == nil then
        exitRadius = math.max(DEFAULT_EXIT_RADIUS, startRadius + MIN_HYSTERESIS)
    else
        exitRadius = marker.exitRadius
        assert(
            Util.isFiniteNumber(exitRadius) and exitRadius >= 0,
            "Callout exitRadius must be a non-negative finite number"
        )
        assert(
            exitRadius >= startRadius + MIN_HYSTERESIS,
            "Callout exitRadius must be >= startRadius + " .. MIN_HYSTERESIS
        )
    end

    if marker.permanent ~= nil then
        assert(type(marker.permanent) == "boolean", "Callout permanent must be a boolean")
    end

    local wrapWidth = marker.wrapWidth == nil and DEFAULT_WRAP_WIDTH or marker.wrapWidth
    assert(Util.isFiniteNumber(wrapWidth) and wrapWidth > 0, "Callout wrapWidth must be positive")

    local normalized = Util.shallowCopy(marker)
    normalized.type = "callout"
    normalized.apex = marker.apex or 0
    normalized.startRadius = startRadius
    normalized.exitRadius = exitRadius
    normalized.wrapWidth = wrapWidth
    normalized.permanent = marker.permanent == true

    return {
        marker = normalized,
        key = markerKey(normalized),
        startRadius = startRadius,
        exitRadius = exitRadius,
        wrapWidth = wrapWidth,
        permanent = normalized.permanent,
        active = false,
        progress = 0,
        shown = false,
        consumed = false,
    }
end

---Build a callout system from authored `MarkerSpec` records.
---@param markers MarkerSpec[] Callout markers to track.
---@return CalloutSystem
function CalloutSystem.new(markers)
    local self = setmetatable({ entries = {} }, CalloutSystem)
    for _, marker in ipairs(markers or {}) do
        assert(type(marker) == "table", "CalloutSystem.new requires marker tables")
        if marker.type == nil or marker.type == "callout" then
            self.entries[#self.entries + 1] = buildEntry(marker)
        end
    end
    return self
end

---Update proximity, trigger gating, elevation matching, and fade/slide progress.
---A `permanent` marker records its dismissal in `Save` on first activation and stays visible until
---the player leaves its `exitRadius`; subsequent visits or reloads stay suppressed.
---@param player Player? Active player; nil, dead, or removed players hide every callout.
---@param dt number Elapsed seconds, frozen by pause/hitstop.
---@return nil
function CalloutSystem:update(player, dt)
    dt = math.max(0, dt or 0)

    local playerValid = false
    local px, py, playerElevation = 0, 0, 0
    if player and not (player.isRemoved and player:isRemoved()) and not (player.isDead and player:isDead()) then
        playerValid = true
        px = player.x or 0
        py = player.y or 0
        playerElevation = player.elevation or 0
    end

    for _, entry in ipairs(self.entries) do
        local marker = entry.marker
        local canShow = playerValid and Triggers.allows(marker)
        if canShow and math.abs(playerElevation - Height.toPixels(marker.apex or 0)) >= 1 then
            canShow = false
        end

        local distSq = 0
        if canShow then
            distSq = Util.distanceSquared(px, py, marker.x, marker.y)
        end

        if entry.active then
            if not canShow or distSq > entry.exitRadius * entry.exitRadius then
                entry.active = false
            end
        elseif canShow and distSq <= entry.startRadius * entry.startRadius then
            local dismissed = entry.permanent and (entry.consumed or Save.getState("callouts", entry.key) == true)
            if not dismissed then
                entry.active = true
                if entry.permanent then
                    entry.consumed = true
                    Save.setState("callouts", entry.key, true)
                end
            end
        end

        if entry.active then
            entry.progress = math.min(1, entry.progress + dt / FADE_DURATION)
        else
            entry.progress = math.max(0, entry.progress - dt / FADE_DURATION)
        end
        entry.shown = entry.active or entry.progress > 0
    end
end

---Draw active and fading callouts in world space.
---@return nil
function CalloutSystem:draw()
    local anyVisible = false
    for _, entry in ipairs(self.entries) do
        if entry.progress > 0 then
            anyVisible = true
            break
        end
    end
    if not anyVisible then
        return
    end

    Util.safeDraw(function()
        local textColor = GTheme.colors.text
        local shadowColor = GTheme.colors.textShadow
        local lineHeight = Fonts.measureHeight("dialogue")
        for _, entry in ipairs(self.entries) do
            if entry.progress > 0 then
                local eased = 1 - (1 - entry.progress) * (1 - entry.progress)
                local slide = (1 - eased) * SLIDE_DISTANCE
                local color = { textColor[1], textColor[2], textColor[3], (textColor[4] or 1) * eased }
                local shadow = { shadowColor[1], shadowColor[2], shadowColor[3], (shadowColor[4] or 1) * eased }
                local marker = entry.marker
                local text = Input.resolvePrompts(marker.text)
                local _, lines = Fonts.wrap("dialogue", text, entry.wrapWidth)
                local baseX = marker.x - entry.wrapWidth / 2
                local baseY = marker.y - Height.toPixels(marker.apex or 0) - #lines * lineHeight - TEXT_OFFSET_Y + slide
                for i, line in ipairs(lines) do
                    Fonts.print("dialogue", line, baseX, baseY + (i - 1) * lineHeight, {
                        width = entry.wrapWidth,
                        align = "center",
                        color = color,
                        shadow = shadow,
                        shadowOffset = 1,
                    })
                end
            end
        end
    end)
end

return CalloutSystem
