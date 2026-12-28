---GPU-rendered 1-texel-per-world-pixel surface mask for shadow clipping at cliff ledges.
---Encodes `(surfaceHeightPx, capGroupId)` into an RGBA8 offscreen Canvas in exact static sort order:
---  - `R + 256 * G`: surface height in pixels (0 = ground, 65535 = wall face or void).
---  - `B + 256 * A`: cap-group / cluster ID (0 = ground or void).

---@class SurfaceMask
---@field canvas love.Canvas? Backing RGBA8 offscreen canvas (`dpiscale = 1`, nearest filter).
---@field originX number World X of texel `(0, 0)`.
---@field originY number World Y of texel `(0, 0)`.
---@field width integer Mask width in world pixels.
---@field height integer Mask height in world pixels.
---@field groundVoid boolean True when `groundBlock == "none"` (ground level is empty void).
local SurfaceMask = {}
SurfaceMask.__index = SurfaceMask

local VOID_HEIGHT = 65535

---Pack two 16-bit non-negative integers `(heightPx, groupId)` into normalized RGBA8 channels.
---@param heightPx integer
---@param groupId integer
---@return number r
---@return number g
---@return number b
---@return number a
local function encodeSurface(heightPx, groupId)
    local h = math.max(0, math.min(VOID_HEIGHT, math.floor(heightPx + 0.5)))
    local id = math.max(0, math.min(VOID_HEIGHT, math.floor(groupId + 0.5)))
    local r = (h % 256) / 255
    local g = math.floor(h / 256) / 255
    local b = (id % 256) / 255
    local a = math.floor(id / 256) / 255
    return r, g, b, a
end

---Rebuild the surface mask from `compiled`, the already-sorted `staticPool[1..staticCount]`,
---and any active runtime platform decks (`platforms`).
---Rasterizes elevated caps, cap-backing underlays, opaque cliff wall faces, platform decks, and solid prop tops
---(encoded with `groupId = 0` so shadows cross cliff-to-bridge seams seamlessly).
---@param compiled CompiledMap
---@param staticPool RenderEntry[]
---@param staticCount integer
---@param groundBlock? string
---@param platforms? PlatformRecord[]
---@return nil
function SurfaceMask:build(compiled, staticPool, staticCount, groundBlock, platforms)
    local minX = 0
    local maxX = compiled.width * compiled.tileWidth
    local minY = -(compiled.topOverhangPx or 0)
    local maxY = compiled.height * compiled.tileHeight

    for i = 1, staticCount do
        local entry = staticPool[i]
        if entry.kind == "tile" and (entry.maskRole == "cap" or entry.maskRole == "wall") then
            local ex, ey, ew, eh = entry.x, entry.y, entry.width, entry.height
            if ex and ey and ew and eh then
                if ex < minX then
                    minX = ex
                end
                if ex + ew > maxX then
                    maxX = ex + ew
                end
                if ey < minY then
                    minY = ey
                end
                if ey + eh > maxY then
                    maxY = ey + eh
                end
            end
        end
    end

    if platforms then
        for i = 1, #platforms do
            local plat = platforms[i]
            local owner = plat.owner
            if owner and not owner:isRemoved() then
                if plat.isSolidTop then
                    local elev = plat.elevation
                    if elev and elev > 0 then
                        minX = math.min(minX, plat.left)
                        maxX = math.max(maxX, plat.right)
                        minY = math.min(minY, plat.top - elev)
                        maxY = math.max(maxY, plat.bottom - elev)
                    end
                else
                    local dx, dy = owner:getDrawPosition()
                    local ox = owner.originX or (owner.width / 2)
                    local oy = owner.originY or (owner.height / 2)
                    local x0, y0 = dx - ox * owner.scale, dy - oy * owner.scale
                    local x1, y1 = x0 + owner.width * owner.scale, y0 + owner.height * owner.scale
                    if x0 < minX then
                        minX = x0
                    end
                    if x1 > maxX then
                        maxX = x1
                    end
                    if y0 < minY then
                        minY = y0
                    end
                    if y1 > maxY then
                        maxY = y1
                    end
                end
            end
        end
    end

    local width = math.max(1, math.ceil(maxX - minX))
    local height = math.max(1, math.ceil(maxY - minY))

    if not self.canvas or self.width ~= width or self.height ~= height then
        if self.canvas then
            self.canvas:release()
        end
        self.canvas = love.graphics.newCanvas(width, height, { format = "rgba8", dpiscale = 1 })
        self.canvas:setFilter("nearest", "nearest")
    end

    self.originX = minX
    self.originY = minY
    self.width = width
    self.height = height
    self.groundVoid = (groundBlock == "none")

    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.setCanvas(self.canvas)

    if self.groundVoid then
        local r, g, b, a = encodeSurface(VOID_HEIGHT, 0)
        love.graphics.clear(r, g, b, a)
    else
        love.graphics.clear(0, 0, 0, 0)
    end

    love.graphics.translate(-minX, -minY)
    love.graphics.setColor(1, 1, 1, 1)
    -- `replace` with `premultiplied` writes raw RGBA8 bytes verbatim even when `uEncoded.a == 0`.
    love.graphics.setBlendMode("replace", "premultiplied")

    local shader = GShaders.surfaceMaskEncode
    love.graphics.setShader(shader)

    local lastKey = nil
    local encoded = { 0, 0, 0, 0 }

    -- When `groundBlock == "none"` (e.g. indoor rooms like `map-tent`), rasterize explicit height-0
    -- flat ground tiles with `(0, 0)` so shadows land on interior floors while clipping off black void.
    if self.groundVoid and compiled.flatGroundTiles and #compiled.flatGroundTiles > 0 then
        lastKey = 0
        encoded[1], encoded[2], encoded[3], encoded[4] = encodeSurface(0, 0)
        shader:send("uEncoded", encoded)
        local flatTiles = compiled.flatGroundTiles
        for i = 1, #flatTiles do
            local tile = flatTiles[i]
            local quad, image = TileAtlas.getQuad(tile.tileset, tile.tileId)
            love.graphics.draw(image, quad, tile.x, tile.y)
        end
    end

    for i = 1, staticCount do
        local entry = staticPool[i]
        if entry.kind == "tile" and (entry.maskRole == "cap" or entry.maskRole == "wall") then
            local encHeight, encGroup
            if entry.maskRole == "wall" then
                encHeight = VOID_HEIGHT
                encGroup = 0
            else
                encHeight = entry.maskElevation or 0
                encGroup = entry.maskGroupId or 0
            end

            local key = encHeight * 65536 + encGroup
            if key ~= lastKey then
                lastKey = key
                encoded[1], encoded[2], encoded[3], encoded[4] = encodeSurface(encHeight, encGroup)
                shader:send("uEncoded", encoded)
            end

            local quad, image = TileAtlas.getQuad(entry.tileset, entry.tileId)
            love.graphics.draw(image, quad, entry.x, entry.y)
        end
    end

    -- Rasterize active platform decks (e.g. bridges) ascending by elevation with groupId = 0
    -- so shadows cross cliff-to-bridge seams cleanly and clip off bridge sides.
    if platforms and #platforms > 0 then
        local sortedPlats = {}
        for i = 1, #platforms do
            sortedPlats[i] = platforms[i]
        end
        table.sort(sortedPlats, function(a, b)
            return a.elevation < b.elevation
        end)

        for i = 1, #sortedPlats do
            local plat = sortedPlats[i]
            local owner = plat.owner
            if owner and not owner:isRemoved() and plat.elevation > 0 then
                local encHeight = plat.elevation
                local key = encHeight * 65536
                if key ~= lastKey then
                    lastKey = key
                    encoded[1], encoded[2], encoded[3], encoded[4] = encodeSurface(encHeight, 0)
                    shader:send("uEncoded", encoded)
                end
                if plat.isSolidTop then
                    -- The default 1x1 white texture keeps alpha at 1 so `uEncoded` writes verbatim.
                    love.graphics.rectangle(
                        "fill",
                        plat.left,
                        plat.top - plat.elevation,
                        plat.right - plat.left,
                        plat.bottom - plat.top
                    )
                else
                    owner:draw()
                end
            end
        end
    end

    love.graphics.pop()
end

---Return the backing mask texture canvas, or nil if not built.
---@return love.Canvas?
function SurfaceMask:getTexture()
    return self.canvas
end

---Return the world-space origin and dimensions `(originX, originY, width, height)` of the mask.
---@return number originX
---@return number originY
---@return integer width
---@return integer height
function SurfaceMask:getBounds()
    return self.originX, self.originY, self.width, self.height
end

---Release the backing canvas and reset mask bounds.
---@return nil
function SurfaceMask:clear()
    if self.canvas then
        self.canvas:release()
        self.canvas = nil
    end
    self.originX = 0
    self.originY = 0
    self.width = 0
    self.height = 0
    self.groundVoid = false
end

---Create a new `SurfaceMask`.
---@return SurfaceMask
function SurfaceMask.new()
    local self = setmetatable({}, SurfaceMask)
    self.canvas = nil
    self.originX = 0
    self.originY = 0
    self.width = 0
    self.height = 0
    self.groundVoid = false
    return self
end

return SurfaceMask
