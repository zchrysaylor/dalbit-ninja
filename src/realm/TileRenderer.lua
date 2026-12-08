---Height-aware Y-sorted tile and vessel renderer.
---Coordinates static `SpriteBatch` building, `SurfaceMask`, `DepthSorter`, `shadowProjection`,
---camera culling, and the 3-pass draw pipeline (flat ground -> merged Y-sorted stream -> flat overhead).
---Decoupled from `Realm`: callers pass an explicit list of `RenderGroup` draw inputs plus `MapQuery`.

local DepthSorter = require("src.realm.DepthSorter")
local shadowProjection = require("src.realm.shadowProjection")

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
---@field visibleCount integer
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

---Build static `SpriteBatch`es grouped by `(layer, tileset)` in `MapData.TERRAIN_LAYERS` order so
---higher height-0 paint layers always draw over lower layers even across different tilesets.
---@param records CompiledTileRecord[]
---@return {tileset: string, batch: love.SpriteBatch}[]
local function buildFlatTerrainBatches(records)
    local batches = {}
    if not records or #records == 0 then
        return batches
    end

    for li = 1, #MapData.TERRAIN_LAYERS do
        local layerName = MapData.TERRAIN_LAYERS[li]
        local layerRecords = {}
        for i = 1, #records do
            if records[i].layer == layerName then
                layerRecords[#layerRecords + 1] = records[i]
            end
        end
        if #layerRecords > 0 then
            local sub = buildFlatBatches(layerRecords)
            for si = 1, #sub do
                batches[#batches + 1] = sub[si]
            end
        end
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
    self.flatTerrainBatches = buildFlatTerrainBatches(compiled.flatGroundTerrain)
    self.flatStickerBatches = buildFlatBatches(compiled.flatGroundStickers)
    self.overheadBatches = buildFlatBatches(compiled.overheadTiles)

    local staticPool, count = self.sorter:buildStatic(compiled)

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
    self.surfaceMask:build(compiled, staticPool, count, groundBlock, platforms)
end

---Rebuild only the GPU surface mask (e.g. when a platform Husk is spawned/removed without changing block tiles).
---@param platforms? PlatformRecord[]
---@return nil
function TileRenderer:rebuildSurfaceMask(platforms)
    if not self.compiled then
        return
    end
    self.surfaceMask:build(self.compiled, self.sorter.staticPool, self.sorter.staticCount, self.groundBlock, platforms)
end

---Cull tile entries in `mergedPool[1..mergedCount]` against padded camera bounds into `visiblePool`.
---@param mergedPool RenderEntry[]
---@param mergedCount integer
---@param minX number
---@param minY number
---@param maxX number
---@param maxY number
---@return nil
function TileRenderer:buildVisiblePool(mergedPool, mergedCount, minX, minY, maxX, maxY)
    local vPool = self.visiblePool
    local vCount = 0

    if not self.cullingEnabled then
        for i = 1, mergedCount do
            vCount = vCount + 1
            vPool[vCount] = mergedPool[i]
        end
    else
        local padMinX = minX - CULL_PADDING
        local padMinY = minY - CULL_PADDING
        local padMaxX = maxX + CULL_PADDING
        local padMaxY = maxY + CULL_PADDING

        for i = 1, mergedCount do
            local entry = mergedPool[i]
            if entry.kind ~= "tile"
                or (
                    entry.x + entry.width >= padMinX
                    and entry.x <= padMaxX
                    and entry.y + entry.height >= padMinY
                    and entry.y <= padMaxY
                )
            then
                vCount = vCount + 1
                vPool[vCount] = entry
            end
        end
    end

    for i = vCount + 1, #vPool do
        vPool[i] = nil
    end
    self.visibleCount = vCount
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

        -- Pass 1: height-0 flat ground fill, flat ground tiles, height-0 dual-grid terrain, and height-0 stickers.
        for i = 1, #self.flatGroundBatches do
            love.graphics.draw(self.flatGroundBatches[i].batch, 0, 0)
        end
        for i = 1, #self.flatTerrainBatches do
            love.graphics.draw(self.flatTerrainBatches[i].batch, 0, 0)
        end
        for i = 1, #self.flatStickerBatches do
            love.graphics.draw(self.flatStickerBatches[i].batch, 0, 0)
        end

        -- Pass 2: gather dynamic draw groups, resolve occlusion, sort & merge with static elevated pool, cull, draw.
        local sorter = self.sorter
        sorter:beginDynamicFrame()

        local shadowMaskEnabled = self.shadowMaskEnabled
        for gi = 1, #drawGroups do
            local group = drawGroups[gi]
            local priority = group.priority
            local alpha = group.alpha
            if group.vessel then
                sorter:addVessel(group.vessel, priority, alpha, mapQuery, shadowMaskEnabled)
            elseif group.vessels then
                local list = group.vessels
                for vi = 1, #list do
                    sorter:addVessel(list[vi], priority, alpha, mapQuery, shadowMaskEnabled)
                end
            end
        end

        sorter:resolveDynamicOcclusion()
        sorter:sortDynamic()
        local mergedPool, mergedCount = sorter:mergePools()
        self:buildVisiblePool(mergedPool, mergedCount, camMinX, camMinY, camMaxX, camMaxY)

        local vPool = self.visiblePool
        local vCount = self.visibleCount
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
                    while j + 1 <= vCount
                        and vPool[j + 1].kind == "tile"
                        and vPool[j + 1].tileset == tileset
                    do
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
                if entry.kind == "proxyShadow" then
                    entry.vessel:drawShadow(entry.shadowTargetElev, entry.shadowProjectionDrop)
                else
                    entry.vessel:drawShadow()
                end
                love.graphics.setColor(1, 1, 1, 1)
                i = i + 1
            elseif entry.kind == "overhang" then
                if entry.previewAlpha then
                    love.graphics.setColor(1, 1, 1, entry.previewAlpha)
                    entry.overhang:draw()
                    love.graphics.setColor(1, 1, 1, 1)
                else
                    entry.overhang:draw()
                end
                i = i + 1
            else
                if entry.previewAlpha then
                    love.graphics.setColor(1, 1, 1, entry.previewAlpha)
                    entry.vessel:draw()
                    love.graphics.setColor(1, 1, 1, 1)
                else
                    entry.vessel:draw()
                end
                i = i + 1
            end
        end

        shadowProjection.deactivate(shadowPass)
        self.lastBatchRunCount = batchRunCount

        -- Pass 3: overhead flat layer (always above elevated geometry and Vessels).
        for k = 1, #self.overheadBatches do
            love.graphics.draw(self.overheadBatches[k].batch, 0, 0)
        end
    end)
end

---Toggle camera tile culling (useful for verifying draw-order parity).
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

---Return the GPU surface mask instance used for shadow clipping.
---@return SurfaceMask
function TileRenderer:getSurfaceMask()
    return self.surfaceMask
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
    return self.visiblePool, self.visibleCount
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
    self.visibleCount = 0
    self.lastBatchRunCount = 0
    for i = 1, #self.visiblePool do
        self.visiblePool[i] = nil
    end
end

---Create a new `TileRenderer`.
---@return TileRenderer
function TileRenderer.new()
    local self = setmetatable({}, TileRenderer)
    self.compiled = nil
    self.groundBlock = nil
    self.sorter = DepthSorter.new()
    self.flatGroundBatches = {}
    self.flatTerrainBatches = {}
    self.flatStickerBatches = {}
    self.overheadBatches = {}
    self.sortedBatches = {}
    self.surfaceMask = SurfaceMask.new()
    self.shadowPass = shadowProjection.newShaderPass(self.surfaceMask)
    self.shadowMaskEnabled = true
    self.visiblePool = {}
    self.visibleCount = 0
    self.lastBatchRunCount = 0
    self.cullingEnabled = true
    self.batchingEnabled = true
    return self
end

return TileRenderer
