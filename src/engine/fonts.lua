---Scale-aware font manager inspired by Moonshire's native-resolution text pipeline.
---Font roles are registered with logical sizes in base UI pixels (`1x = BASE_VIEW_HEIGHT`).
---Each role is rasterized at `baseSize * scale` and cached by pixel size, rebuilt whenever
---the window resizes, and drawn at 1:1 native screen pixels so both non-pixel and pixel
---fonts stay razor-sharp at every window size.

---@class FontDef
---@field path string Path to the `.ttf` or `.otf` font file.
---@field baseSize number Logical size in base UI pixels (scaled by `View.getScale()`).
---@field pixel? boolean True for pixel fonts (`"none"` hinting + `"nearest"` filter); false/nil for smooth vector fonts (`"normal"` hinting + `"linear"` filter).
---@field lineHeight? number Optional line-height multiplier applied to each rasterized font.
---@field fallback? string Path to a font that supplies any character `path` does not map.

---@class FontPrintOpts
---@field scale? number Explicit scale override (defaults to the active graphics transform scale in `Fonts.print`, or `Fonts.scale` in `Fonts.printScreen`).
---@field width? number Logical box width for horizontal alignment (`"left"`, `"center"`, `"right"`).
---@field height? number Logical box height for vertical alignment (`valign = "middle"`).
---@field align? "left"|"center"|"right" Horizontal alignment within `width` (defaults to `"left"`).
---@field valign? "top"|"middle" Vertical alignment within `height` (defaults to `"top"`).
---@field color? ThemeColor Optional text color (defaults to current `love.graphics.getColor()`).
---@field shadow? ThemeColor Optional drop-shadow color drawn beneath the text.
---@field shadowOffset? number Shadow offset in logical pixels (defaults to `0.5`, clamped to at least 1 screen pixel).
---@field lineHeight? number Optional temporary line-height override for multi-line draws.

---@class fonts
---@field scale number Active window/UI scale from the last `Fonts.rebuild` call.
---@field defs table<string, FontDef> Registered font role definitions.
---@field current table<string, love.Font> Active `love.Font` per role at `Fonts.scale`.
local fonts = {}

fonts.scale = 1
fonts.defs = {}
fonts.current = {}

---@type table<string, table<integer, love.Font>>
local cache = {}

---@type (fun(scale: number))[]
local listeners = {}

---Compute the rasterized pixel size for a definition at `scale`.
---@param def FontDef
---@param scale number
---@return integer
local function toPixelSize(def, scale)
    return math.max(1, math.floor(def.baseSize * scale + 0.5))
end

---Look up a registered font definition or raise an explicit error.
---@param role string
---@return FontDef
local function requireDef(role)
    return assert(fonts.defs[role], "Unknown font role: " .. tostring(role))
end

---Register (or replace) a named font role definition.
---@param role string
---@param def FontDef
---@return nil
function fonts.register(role, def)
    assert(type(role) == "string" and role ~= "", "Font role name must be a non-empty string")
    assert(type(def) == "table" and type(def.path) == "string", "Font def requires a path")
    assert(type(def.baseSize) == "number" and def.baseSize > 0, "Font def requires a positive baseSize")

    fonts.defs[role] = {
        path = def.path,
        baseSize = def.baseSize,
        pixel = def.pixel == true,
        lineHeight = def.lineHeight,
        fallback = def.fallback,
    }
    cache[role] = {}
end

---Return a cached `love.Font` for `role` rasterized for `scale` (defaults to `Fonts.scale`).
---@param role string
---@param scale? number
---@return love.Font
function fonts.get(role, scale)
    local def = requireDef(role)
    local effectiveScale = scale or fonts.scale
    local pixelSize = toPixelSize(def, effectiveScale)
    local roleCache = cache[role]
    local font = roleCache[pixelSize]
    if font then
        return font
    end

    local hinting = def.pixel and "none" or "normal"
    font = love.graphics.newFont(def.path, pixelSize, hinting)
    if def.fallback then
        font:setFallbacks(love.graphics.newFont(def.fallback, pixelSize, hinting))
    end
    if def.pixel then
        font:setFilter("nearest", "nearest")
    else
        font:setFilter("linear", "linear")
    end
    if def.lineHeight then
        font:setLineHeight(def.lineHeight)
    end
    roleCache[pixelSize] = font
    return font
end

---Rebuild all active role fonts for `scale` (defaults to `View.getScale()`), update `GFonts`,
---and notify listeners registered via `Fonts.onRebuild`.
---@param scale? number
---@return number scale
function fonts.rebuild(scale)
    local nextScale = scale or View.getScale()
    fonts.scale = nextScale

    for role in pairs(fonts.defs) do
        local font = fonts.get(role, nextScale)
        fonts.current[role] = font
        if GFonts then
            GFonts[role] = font
        end
    end

    for _, listener in ipairs(listeners) do
        listener(nextScale)
    end

    return nextScale
end

---Register a callback invoked whenever `Fonts.rebuild` runs (e.g. to sync themes or re-wrap dialogue).
---@param listener fun(scale: number)
---@return nil
function fonts.onRebuild(listener)
    table.insert(listeners, listener)
end

---Measure the width of `text` in logical UI units at `scale` (defaults to `Fonts.scale`).
---@param role string
---@param text string
---@param scale? number
---@return number
function fonts.measureWidth(role, text, scale)
    local effectiveScale = scale or fonts.scale
    return fonts.get(role, effectiveScale):getWidth(text) / effectiveScale
end

---Measure the line height of `role` in logical UI units at `scale` (defaults to `Fonts.scale`).
---@param role string
---@param scale? number
---@return number
function fonts.measureHeight(role, scale)
    local effectiveScale = scale or fonts.scale
    return fonts.get(role, effectiveScale):getHeight() / effectiveScale
end

---Wrap `text` to `logicalWidth` UI units at `scale` (defaults to `Fonts.scale`).
---@param role string
---@param text string
---@param logicalWidth number
---@param scale? number
---@return number maxLogicalWidth
---@return string[] lines
function fonts.wrap(role, text, logicalWidth, scale)
    local effectiveScale = scale or fonts.scale
    local font = fonts.get(role, effectiveScale)
    local maxPixelWidth, lines = font:getWrap(text, math.max(1, math.floor(logicalWidth * effectiveScale)))
    return maxPixelWidth / effectiveScale, lines
end

---Internal screen-pixel draw shared by `Fonts.print` and `Fonts.printScreen`.
---@param font love.Font
---@param text string
---@param sx number Screen x in physical pixels.
---@param sy number Screen y in physical pixels.
---@param scale number Effective UI/window scale.
---@param opts? FontPrintOpts
---@return nil
local function drawAtScreen(font, text, sx, sy, scale, opts)
    local drawX = sx
    local drawY = sy

    if opts and opts.width then
        local boxW = opts.width * scale
        local textW = font:getWidth(text)
        local align = opts.align or "left"
        if align == "center" then
            drawX = sx + (boxW - textW) / 2
        elseif align == "right" then
            drawX = sx + (boxW - textW)
        end
    end

    if opts and opts.height and opts.valign == "middle" then
        local boxH = opts.height * scale
        drawY = sy + (boxH - font:getHeight()) / 2
    end

    local snappedX = math.floor(drawX + 0.5)
    local snappedY = math.floor(drawY + 0.5)

    local prevFont = love.graphics.getFont()
    local prevR, prevG, prevB, prevA = love.graphics.getColor()
    local prevLineHeight
    if opts and opts.lineHeight then
        prevLineHeight = font:getLineHeight()
        font:setLineHeight(opts.lineHeight)
    end

    love.graphics.setFont(font)

    if opts and opts.shadow then
        local shadowOffset = math.max(1, math.floor((opts.shadowOffset or 0.5) * scale + 0.5))
        love.graphics.setColor(opts.shadow)
        love.graphics.print(text, snappedX, snappedY + shadowOffset)
    end

    if opts and opts.color then
        love.graphics.setColor(opts.color)
    else
        love.graphics.setColor(prevR, prevG, prevB, prevA)
    end
    love.graphics.print(text, snappedX, snappedY)

    if prevLineHeight then
        font:setLineHeight(prevLineHeight)
    end
    if prevFont then
        love.graphics.setFont(prevFont)
    end
    if opts and (opts.color or opts.shadow) then
        love.graphics.setColor(prevR, prevG, prevB, prevA)
    end
end

---Draw `text` at 1:1 native screen pixels from logical coordinates `(x, y)` inside the active
---graphics transform (e.g. `MenuView`, `hanokView`, or world-space camera transforms).
---@param role string
---@param text string
---@param x number Logical x in the current graphics coordinate space.
---@param y number Logical y in the current graphics coordinate space.
---@param opts? FontPrintOpts
---@return nil
function fonts.print(role, text, x, y, opts)
    local sx, sy = love.graphics.transformPoint(x, y)
    local sx2, sy2 = love.graphics.transformPoint(x + 1, y)
    local transformScale = math.sqrt((sx2 - sx) ^ 2 + (sy2 - sy) ^ 2)
    local effectiveScale = (opts and opts.scale) or (transformScale > 0 and transformScale or fonts.scale)
    local font = fonts.get(role, effectiveScale)

    love.graphics.push()
    love.graphics.origin()
    drawAtScreen(font, text, sx, sy, effectiveScale, opts)
    love.graphics.pop()
end

---Draw `text` directly at screen-pixel coordinates `(sx, sy)` using `role` rasterized at
---`opts.scale` (or `Fonts.scale`).
---@param role string
---@param text string
---@param sx number Screen x in pixels.
---@param sy number Screen y in pixels.
---@param opts? FontPrintOpts
---@return nil
function fonts.printScreen(role, text, sx, sy, opts)
    local effectiveScale = (opts and opts.scale) or fonts.scale
    local font = fonts.get(role, effectiveScale)
    drawAtScreen(font, text, sx, sy, effectiveScale, opts)
end

return fonts
