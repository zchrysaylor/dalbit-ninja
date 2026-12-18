---Offscreen rendering for scripted playtests. Rendering never advances simulation time.
local capture = {}

---@class ScenarioScreenshotOpts
---@field focus? Vessel|{x: number, y: number} Center a crop on a vessel or world point.
---@field radius? number Half-size in world pixels (default 16).
---@field width? number Explicit crop width in canvas pixels.
---@field height? number Explicit crop height in canvas pixels.
---@field scale? number Integer nearest-neighbor magnification of the crop.
---@field cursor? boolean Draw a crosshair at the current virtual cursor.

---@class ScenarioShot
---@field name string
---@field frame integer
---@field png love.FileData
---@field width number
---@field height number

---@type love.Canvas?
local frame

---Start from a clean draw state, even when called from a probe with its own canvas or shader.
---@param target love.Canvas
---@param draw fun()
local function drawOn(target, draw)
    Util.safeDraw(function()
        love.graphics.reset()
        love.graphics.setDefaultFilter("nearest", "nearest")
        love.graphics.setCanvas(target)
        love.graphics.clear(0, 0, 0, 1)
        draw()
    end)
end

---Project world coordinates using the same snapped camera, shake and DPI as the surface masks.
---@param wx number
---@param wy number
---@return integer x
---@return integer y
function capture.worldToPixel(wx, wy)
    local ox, oy, invScale = Lens.getShaderTransform()
    local canvas = love.graphics.getCanvas()
    local dpi = canvas and canvas:getDPIScale() or love.graphics.getDPIScale()
    local scale = 1 / (invScale * dpi)
    return math.floor((wx - ox) * scale), math.floor((wy - oy) * scale)
end

---Mark a world-space aim point or a screen-space UI hover in canvas pixels.
local function drawCursor(world)
    local x, y = Input.getMousePosition()
    if world then
        x, y = capture.worldToPixel(world.x, world.y)
    end
    x, y = math.floor(x + 0.5), math.floor(y + 0.5)
    love.graphics.setColor(GTheme.colors.textShadow)
    love.graphics.rectangle("fill", x - 6, y - 1, 13, 3)
    love.graphics.rectangle("fill", x - 1, y - 6, 3, 13)
    love.graphics.setColor(GTheme.colors.textFocused)
    love.graphics.rectangle("fill", x - 5, y, 11, 1)
    love.graphics.rectangle("fill", x, y - 5, 1, 11)
end

---Center the crop on the visible sprite, clamping the region to the viewport.
---@param source love.Canvas
---@param opts ScenarioScreenshotOpts
---@return love.ImageData
local function crop(source, opts)
    local w, h = source:getDimensions()
    local focus = opts.focus
    local x, y = focus.x, focus.y
    if focus.getDrawPosition then
        x, y = focus:getDrawPosition()
        if focus.originY and focus.height then
            y = y + (focus.height / 2 - focus.originY) * focus.scale
        end
    end
    local cx, cy = capture.worldToPixel(x, y)
    local size = 2 * (opts.radius or 16) * View.getScale()
    local cw = math.min(w, math.max(1, math.floor((opts.width or size) + 0.5)))
    local ch = math.min(h, math.max(1, math.floor((opts.height or size) + 0.5)))
    local left = math.max(0, math.min(w - cw, math.floor(cx - cw / 2)))
    local top = math.max(0, math.min(h - ch, math.floor(cy - ch / 2)))
    local scale = math.max(1, math.floor(opts.scale or 1))
    local target = love.graphics.newCanvas(cw * scale, ch * scale, { dpiscale = 1 })
    drawOn(target, function()
        love.graphics.draw(source, -left * scale, -top * scale, 0, scale, scale)
    end)
    local pixels = target:newImageData()
    target:release()
    return pixels
end

---Capture a full game draw or a realm-only draw on the same reusable canvas.
---@param draw fun()
---@param opts? ScenarioScreenshotOpts
---@param worldCursor? {x: number, y: number}
---@return love.ImageData
function capture.render(draw, opts, worldCursor)
    local w, h = View.getWidth(), View.getHeight()
    if not frame or frame:getWidth() ~= w or frame:getHeight() ~= h then
        frame = love.graphics.newCanvas(w, h, { dpiscale = 1 })
        frame:setFilter("nearest", "nearest")
    end
    drawOn(frame, function()
        draw()
        if opts and opts.cursor then
            drawCursor(worldCursor)
        end
    end)
    if opts and opts.focus then
        return crop(frame, opts)
    end
    return frame:newImageData()
end

---Save the shot immediately. Keep only the compressed PNG if a sheet was requested.
---@param path string
---@param pixels love.ImageData
---@return love.FileData
function capture.save(path, pixels)
    local png = pixels:encode("png")
    pixels:release()
    local file = assert(io.open(path, "wb"))
    assert(file:write(png:getString()))
    assert(file:close())
    return png
end

---Compose in capture order, with frame labels and a bounded thumbnail size.
---@param shots ScenarioShot[]
---@return love.ImageData
function capture.sheet(shots)
    local pad, header = 8, 24
    local cols = math.min(4, math.ceil(math.sqrt(#shots)))
    local rows = math.ceil(#shots / cols)
    local tileW, tileH = 180, 0
    for _, shot in ipairs(shots) do
        local scale = math.min(1, 324 / shot.width, 288 / shot.height)
        tileW = math.max(tileW, math.ceil(shot.width * scale))
        tileH = math.max(tileH, math.ceil(shot.height * scale))
    end
    local w = pad + cols * (tileW + pad)
    local h = pad + rows * (tileH + header + pad)
    local target = love.graphics.newCanvas(w, h, { dpiscale = 1 })
    drawOn(target, function()
        local font = Fonts.get("title", 1.6)
        love.graphics.setFont(font)
        love.graphics.clear(GTheme.colors.textShadow)
        for i, shot in ipairs(shots) do
            local x = pad + ((i - 1) % cols) * (tileW + pad)
            local y = pad + math.floor((i - 1) / cols) * (tileH + header + pad)
            local label = string.format("f%d   %s", shot.frame, shot.name)
            love.graphics.setColor(GTheme.colors.textFocused)
            love.graphics.print(label, x, y, 0, math.min(1, tileW / font:getWidth(label)))

            local img = love.graphics.newImage(shot.png)
            local scale = math.min(1, tileW / shot.width, tileH / shot.height)
            local left = x + math.floor((tileW - shot.width * scale) / 2)
            local top = y + header + math.floor((tileH - shot.height * scale) / 2)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.draw(img, left, top, 0, scale, scale)
            img:release()
        end
    end)
    local data = target:newImageData()
    target:release()
    return data
end

return capture
