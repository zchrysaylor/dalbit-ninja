---Height-aware Y-sorted tile and vessel renderer.
---Coordinates static `SpriteBatch` building, `SurfaceMask`, `DepthSorter`, `shadowProjection`,
---camera culling, and the 3-pass draw pipeline (flat ground -> merged Y-sorted stream -> flat overhead).
---Decoupled from `Realm`: callers pass an explicit list of `RenderGroup` draw inputs plus `MapQuery`.

local DepthSorter = require("src.tilemap.render.DepthSorter")
local SurfaceMask = require("src.tilemap.render.SurfaceMask")
local shadowProjection = require("src.tilemap.render.shadowProjection")

---@class RenderGroup
---@field vessel? Vessel Single Vessel to draw (e.g. player or translucent editor ghost).
---@field vessels? Vessel[] Array of Vessels to draw (e.g. husks, souls, projectiles).
---@field priority number Base `drawLayers.PRIORITY` rank for this group.
---@field alpha? number Optional opacity override (skips shadows when set; used for editor preview ghosts).

---@class TileRenderer
---@field compiled CompiledMap? Last compiled map data.
---@field groundBlock? string Ground material ID from last `build()`.
---@field sorter DepthSorter Height-aware depth sorter owning static/dynamic/merged pools.
---@field flatGroundBatches {tileset: string, batch: love.SpriteBatch}[]
---@field flatTerrainBatches {tileset: string, batch: love.SpriteBatch}[]
---@field flatStickerBatches {tileset: string, batch: love.SpriteBatch}[]
---@field overheadBatches {tileset: string, batch: love.SpriteBatch}[]
---@field surfaceMask SurfaceMask GPU-rendered surface mask for shadow clipping at cliff ledges.
---@field shadowPass ShadowShaderPass Reusable per-frame shadow-mask shader uniform state.
---@field shadowMaskEnabled boolean Toggle GPU shadow mask clipping (default true).
---@field sortedBatches table<string, love.SpriteBatch> Static SpriteBatches for `sorter.staticPool` tiles.
---@field visiblePool RenderEntry[] Camera-culled slice of `sorter.mergedPool`.
---@field lastBatchRunCount integer Number of `SpriteBatch:setDrawRange` submissions in the last `draw()`.
---@field cullingEnabled boolean Toggle camera culling (default true; disable to verify order parity).
---@field batchingEnabled boolean Toggle `setDrawRange` batching (default true; disable to verify order parity).
local TileRenderer = {}
TileRenderer.__index = TileRenderer

local CULL_PADDING = 32
local FLAT_BATCH_CELL_SIZE = 16

---Build static `SpriteBatch`es preserving exact input list order for overlapping records while
---coalescing non-overlapping records from the same tileset into minimal batches.
---@param records CompiledTileRecord[]
---@return {tileset: string, batch: love.SpriteBatch}[]
local function buildFlatBatches(records)
    ---@type {tileset: string, records: CompiledTileRecord[]}[]
    local groups = {}
    ---@type table<integer, table<integer, integer>>
    local cellMaxGroup = {}

    for i = 1, #records do
        local rec = records[i]
        local w = math.max(1, rec.width or FLAT_BATCH_CELL_SIZE)
        local h = math.max(1, rec.height or FLAT_BATCH_CELL_SIZE)
        local c0 = math.floor(rec.x / FLAT_BATCH_CELL_SIZE)
        local c1 = math.floor((rec.x + w - 1) / FLAT_BATCH_CELL_SIZE)
        local r0 = math.floor(rec.y / FLAT_BATCH_CELL_SIZE)
        local r1 = math.floor((rec.y + h - 1) / FLAT_BATCH_CELL_SIZE)

        local minGroup = 0
        for r = r0, r1 do
            local rowMap = cellMaxGroup[r]
            if rowMap then
                for c = c0, c1 do
                    local g = rowMap[c]
                    if g and g > minGroup then
                        minGroup = g
                    end
                end
            end
        end

        local startIdx = 1
        if minGroup > 0 then
            startIdx = groups[minGroup].tileset == rec.tileset and minGroup or (minGroup + 1)
        end

        local targetIdx = nil
        for g = startIdx, #groups do
            if groups[g].tileset == rec.tileset then
                targetIdx = g
                break
            end
        end

        if not targetIdx then
            targetIdx = #groups + 1
            groups[targetIdx] = { tileset = rec.tileset, records = {} }
        end

        local list = groups[targetIdx].records
        list[#list + 1] = rec

        for r = r0, r1 do
            local rowMap = cellMaxGroup[r]
            if not rowMap then
                rowMap = {}
                cellMaxGroup[r] = rowMap
            end
            for c = c0, c1 do
                if targetIdx > (rowMap[c] or 0) then
                    rowMap[c] = targetIdx
                end
            end
        end
    end

    local batches = {}
    for i = 1, #groups do
        local id = groups[i].tileset
        local set = TileAtlas.getTileset(id)
        local list = groups[i].records
        local batch = love.graphics.newSpriteBatch(set.image, math.max(1, #list), "static")
        for j = 1, #list do
            local rec = list[j]
            local quad = TileAtlas.getQuad(id, rec.tileId)
            batch:add(quad, rec.x, rec.y)
        end
        batches[i] = { tileset = id, batch = batch }
    end

    return batches
end

---Rebuild all static batches, sorted elevated static pool, `SpriteBatch` slot indexes,
---and the GPU surface mask used for shadow clipping.
---@param compiled CompiledMap
---@param groundBlock? string
---@param platforms? PlatformRecord[]
---@return nil
function TileRenderer:build(compiled, groundBlock, platforms)
    self.compiled = compiled
    self.groundBlock = groundBlock
    self.flatGroundBatches = buildFlatBatches(compiled.flatGroundTiles)
    self.flatTerrainBatches = buildFlatBatches(compiled.flatGroundTerrain)
    self.flatStickerBatches = buildFlatBatches(compiled.flatGroundStickers)
    self.overheadBatches = buildFlatBatches(compiled.overheadTiles)

    self:buildSortedBatches()
    self:rebuildSurfaceMask(platforms)
end

---Rebuild only the terrain or sticker batches without touching the shadow mask.
---@param tool "terrain"|"sticker"
---@return nil
function TileRenderer:refreshOverlay(tool)
    local compiled = self.compiled
    if tool == "terrain" then
        self.flatTerrainBatches = buildFlatBatches(compiled.flatGroundTerrain)
    else
        self.flatStickerBatches = buildFlatBatches(compiled.flatGroundStickers)
    end
    self:buildSortedBatches()
end

---Upload elevated static tile entries into per-tileset `SpriteBatch`es in sorted order.
---@return nil
function TileRenderer:buildSortedBatches()
    local staticPool, count = self.sorter:buildStatic(self.compiled)

    local countsByTileset = {}
    for i = 1, count do
        local tileset = staticPool[i].tileset
        countsByTileset[tileset] = (countsByTileset[tileset] or 0) + 1
    end

    local sortedBatches = {}
    for tilesetId, tileCount in pairs(countsByTileset) do
        local set = TileAtlas.getTileset(tilesetId)
        sortedBatches[tilesetId] = love.graphics.newSpriteBatch(set.image, math.max(1, tileCount), "static")
    end

    -- Upload static SpriteBatches in exact sorted staticPool order so slots are monotonically increasing.
    for i = 1, count do
        local entry = staticPool[i]
        local batch = sortedBatches[entry.tileset]
        local quad = TileAtlas.getQuad(entry.tileset, entry.tileId)
        entry.batchSlot = batch:add(quad, entry.x, entry.y)
    end

    self.sortedBatches = sortedBatches
end

---Rebuild only the GPU surface mask (e.g. when a platform Husk is spawned/removed without changing block tiles).
---@param platforms? PlatformRecord[]
---@return nil
function TileRenderer:rebuildSurfaceMask(platforms)
    if not self.compiled then
        return
    end
    self.surfaceMask:build(self.compiled, self.sorter.staticPool, #self.sorter.staticPool, self.groundBlock, platforms)
end

local function drawFlat(batches)
    for _, item in ipairs(batches) do
        love.graphics.draw(item.batch, 0, 0)
    end
end

---Filter static tile entries in `merged` against the visible camera rectangle.
---Dynamic entries have already passed the camera check before sorting.
---@param merged RenderEntry[]
---@param left number
---@param top number
---@param right number
---@param bottom number
---@return RenderEntry[] visiblePool
---@return integer count
function TileRenderer:buildVisiblePool(merged, left, top, right, bottom)
    local pool, count = self.visiblePool, 0
    for _, entry in ipairs(merged) do
        if
            not self.cullingEnabled
            or entry.kind ~= "tile"
            or (
                entry.x + entry.width >= left
                and entry.x <= right
                and entry.y + entry.height >= top
                and entry.y <= bottom
            )
        then
            count = count + 1
            pool[count] = entry
        end
    end
    for i = count + 1, #pool do
        pool[i] = nil
    end
    return pool, count
end

-- Bound the entire draw group, including rotation about an off-center pivot
-- and all shadow projections between the ground and the supporting surface.
local function visible(vessel, left, top, right, bottom)
    local x, y = vessel:getDrawPosition()
    local w, h = vessel.width, vessel.height
    if vessel.overhang then
        w = math.max(w, vessel.overhang.sprite:getWidth())
        h = math.max(h, vessel.overhang.sprite:getHeight())
    end
    local dx = math.max(w, math.abs(vessel.originX or 0), math.abs(w - (vessel.originX or 0)))
    local dy = math.max(h, math.abs(vessel.originY or 0), math.abs(h - (vessel.originY or 0)))
    local radius = math.sqrt(dx * dx + dy * dy) * vessel.scale
    if x + radius >= left and x - radius <= right and y + radius >= top and y - radius <= bottom then
        return true
    end
    local shadow = vessel.shadow
    if not shadow then
        return false
    end
    x, y = vessel.x + shadow.offsetX, vessel.y + shadow.offsetY
    local hw = shadow.sprite:getWidth() * shadow.scale / 2
    local hh = shadow.sprite:getHeight() * shadow.scale / 2
    return x + hw >= left and x - hw <= right and y + hh >= top and y - vessel.elevation - hh <= bottom
end

---Render all three passes (flat ground, merged Y-sorted stream, flat overhead) for `drawGroups`.
---@param drawGroups RenderGroup[] Dynamic draw groups (vessels, priorities, optional ghost alpha).
---@param mapQuery? MapQuery Runtime map query used for overhang drop-shadow projection.
---@param camMinX number
---@param camMinY number
---@param camMaxX number
---@param camMaxY number
---@return nil
function TileRenderer:draw(drawGroups, mapQuery, camMinX, camMinY, camMaxX, camMaxY)
    Util.safeDraw(function()
        love.graphics.setColor(1, 1, 1, 1)

        -- Flat ground, paint and stickers.
        drawFlat(self.flatGroundBatches)
        drawFlat(self.flatTerrainBatches)
        drawFlat(self.flatStickerBatches)

        local left, top = camMinX - CULL_PADDING, camMinY - CULL_PADDING
        local right, bottom = camMaxX + CULL_PADDING, camMaxY + CULL_PADDING
        -- Pass 2: gather dynamic draw groups, resolve occlusion, sort & merge with static elevated pool, cull, draw.
        local sorter = self.sorter
        sorter:beginDynamicFrame()

        local shadowMaskEnabled = self.shadowMaskEnabled
        local function gather(vessel, group)
            if not vessel or vessel:isRemoved() then
                return
            end
            if self.cullingEnabled and not visible(vessel, left, top, right, bottom) then
                return
            end
            sorter:addVessel(vessel, group.priority, group.alpha, shadowMaskEnabled and mapQuery)
        end
        for _, group in ipairs(drawGroups) do
            if group.vessels then
                for _, vessel in ipairs(group.vessels) do
                    gather(vessel, group)
                end
            else
                gather(group.vessel, group)
            end
        end

        local merged = sorter:mergePools()
        local vPool, vCount = self:buildVisiblePool(merged, left, top, right, bottom)
        local batchRunCount = 0

        local shadowPass = self.shadowPass
        local clusterCapGroup = self.compiled and self.compiled.clusterCapGroup or nil
        shadowProjection.beginPass(shadowPass, shadowMaskEnabled, clusterCapGroup)

        local i = 1
        while i <= vCount do
            local entry = vPool[i]
            local isShadow = entry.kind == "shadow" or entry.kind == "proxyShadow"
            if not isShadow then
                shadowProjection.deactivate(shadowPass)
            end

            if entry.kind == "tile" then
                if self.batchingEnabled then
                    local tileset = entry.tileset
                    local j = i
                    while j + 1 <= vCount and vPool[j + 1].kind == "tile" and vPool[j + 1].tileset == tileset do
                        j = j + 1
                    end

                    local firstSlot = entry.batchSlot
                    local lastSlot = vPool[j].batchSlot
                    local batch = self.sortedBatches[tileset]
                    batch:setDrawRange(firstSlot, lastSlot - firstSlot + 1)
                    love.graphics.draw(batch, 0, 0)
                    batchRunCount = batchRunCount + 1
                    i = j + 1
                else
                    local quad, image = TileAtlas.getQuad(entry.tileset, entry.tileId)
                    love.graphics.draw(image, quad, entry.x, entry.y)
                    i = i + 1
                end
            elseif isShadow then
                shadowProjection.bindForEntry(shadowPass, entry)
                entry.vessel:drawShadow(entry.shadowTargetElev, entry.shadowProjectionDrop)
                love.graphics.setColor(1, 1, 1, 1)
                i = i + 1
            else
                if entry.previewAlpha then
                    love.graphics.setColor(1, 1, 1, entry.previewAlpha)
                end
                local sprite = entry.overhang or entry.vessel
                sprite:draw()
                if entry.previewAlpha then
                    love.graphics.setColor(1, 1, 1, 1)
                end
                i = i + 1
            end
        end

        shadowProjection.deactivate(shadowPass)
        self.lastBatchRunCount = batchRunCount

        -- Pass 3: overhead flat layer (always above elevated geometry and Vessels).
        drawFlat(self.overheadBatches)
    end)
end

---Toggle camera culling for tiles and actors (useful for verifying draw-order parity).
---@param enabled boolean
---@return nil
function TileRenderer:setCullingEnabled(enabled)
    self.cullingEnabled = enabled == true
end

---Toggle `SpriteBatch:setDrawRange` batching (useful for verifying draw-order parity).
---@param enabled boolean
---@return nil
function TileRenderer:setBatchingEnabled(enabled)
    self.batchingEnabled = enabled == true
end

---Toggle GPU surface-mask shadow clipping (enabled by default).
---@param enabled boolean
---@return nil
function TileRenderer:setShadowMaskEnabled(enabled)
    self.shadowMaskEnabled = enabled == true
end

---Return the merged entries from the most recent frame (for debug overlays and scenario checks).
---@return RenderEntry[] entries
---@return integer count
function TileRenderer:getMergedEntries()
    return self.sorter:getMergedEntries()
end

---Return the visible entries from the most recent frame.
---@return RenderEntry[] entries
---@return integer count
function TileRenderer:getVisibleEntries()
    return self.visiblePool, #self.visiblePool
end

---Return the number of `SpriteBatch:setDrawRange` submissions performed in the most recent `draw()`.
---@return integer
function TileRenderer:getLastBatchRunCount()
    return self.lastBatchRunCount
end

---Clear all compiled batches and pooled entries (e.g. on map unload).
---@return nil
function TileRenderer:clear()
    self.compiled = nil
    self.groundBlock = nil
    self.flatGroundBatches = {}
    self.flatTerrainBatches = {}
    self.flatStickerBatches = {}
    self.overheadBatches = {}
    self.sortedBatches = {}
    self.surfaceMask:clear()
    self.sorter:clear()
    self.visiblePool = {}
    self.lastBatchRunCount = 0
end

---Create a new `TileRenderer`.
---@return TileRenderer
function TileRenderer.new()
    local self = setmetatable({}, TileRenderer)
    self.sorter = DepthSorter.new()
    self.surfaceMask = SurfaceMask.new()
    self:clear()
    self.shadowPass = shadowProjection.newShaderPass(self.surfaceMask)
    self.shadowMaskEnabled = true
    self.cullingEnabled = true
    self.batchingEnabled = true
    return self
end

return TileRenderer
