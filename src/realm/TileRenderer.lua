---Height-aware Y-sorted tile and vessel renderer.
---Renders in three passes:
---  1. Flat height-0 ground fill, flat ground layer, and height-0 stickers (static SpriteBatches).
---  2. Single merged Y-sorted stream of elevated tiles, elevated stickers, Vessels, Vessel shadows,
---     and VesselOverhangs, using static SpriteBatch `setDrawRange` runs between dynamic entries.
---  3. Flat overhead layer (static SpriteBatches).

---@class RenderEntry
---@field kind "tile"|"vessel"|"shadow"|"proxyShadow"|"overhang"
---@field drawId integer Stable deterministic tie-breaker ID.
---@field sortY number Ground-plane baseline anchor Y.
---@field effectiveSortY number Final primary sort key (after support bump & cliff rules).
---@field depthSortY number Secondary sort key (preserves ordering among entries sharing a bumped surface).
---@field typePriority number Tie-break priority within equal sort Y.
---@field tilesetOrder integer Numeric tileset order for batch-friendly tie-breaks (0 for dynamic entries).
---@field tileset? string Tileset ID (for `kind == "tile"`).
---@field tileId? string Semantic tile name (for `kind == "tile"`).
---@field batchSlot? integer 1-based slot inside the tileset's sorted `SpriteBatch`.
---@field x? number Projected draw X (for `kind == "tile"`).
---@field y? number Projected draw Y (for `kind == "tile"`).
---@field width? integer Drawn width in pixels (for `kind == "tile"`).
---@field height? integer Drawn height in pixels (for `kind == "tile"`).
---@field clusterId? integer Supporting or owning cluster ID.
---@field columnRun? ColumnRun Owning column run (for tiles) or occluding cliff run (for dynamic entries).
---@field maskRole? "cap"|"wall" Surface-mask rasterization role (`nil` for decals/terrain/seams).
---@field maskElevation? number Surface height in pixels written into the surface mask.
---@field maskGroupId? integer Cap-group / cluster ID written into the surface mask.
---@field vessel? Vessel Owning Vessel (for `vessel`/`shadow`/`proxyShadow`/`overhang`).
---@field overhang? VesselOverhang Owning VesselOverhang (for `overhang`).
---@field ownerEntry? RenderEntry Owning body entry (for primary `shadow` clamping).
---@field isPlatform? boolean True for surface-only platform deck Husks (e.g. bridges).
---@field spriteLeft? number Projected screen left X (dynamic entries).
---@field spriteRight? number Projected screen right X (dynamic entries).
---@field spriteTop? number Projected screen top Y (dynamic entries).
---@field spriteBottom? number Projected screen bottom Y (dynamic entries).
---@field coverEffY? number Cliff-occlusion ceiling (`effectiveSortY`) enforced by the `coverTile` veto.
---@field coverDepthY? number Cliff-occlusion ceiling (`depthSortY`) enforced by the `coverTile` veto.
---@field shadowTargetElev? number Lower target surface elevation in px (for `proxyShadow`).
---@field shadowTargetCluster? integer Lower target cap-group ID (for `proxyShadow`).
---@field shadowProjectionDrop? number Drop distance `casterElev - lowerElev` in px (for `proxyShadow`).
---@field shadowCasterHeight? number Caster surface elevation in px (for `proxyShadow`).
---@field previewAlpha? number Optional opacity override for translucent editor ghosts.

---@class TileRenderer
---@field compiled CompiledMap? Last compiled map data.
---@field flatGroundBatches {tileset: string, batch: love.SpriteBatch}[]
---@field flatTerrainBatches {tileset: string, batch: love.SpriteBatch}[]
---@field flatStickerBatches {tileset: string, batch: love.SpriteBatch}[]
---@field overheadBatches {tileset: string, batch: love.SpriteBatch}[]
---@field surfaceMask SurfaceMask GPU-rendered surface mask for shadow clipping at cliff ledges.
---@field shadowMaskEnabled boolean Toggle GPU shadow mask clipping (default true).
---@field sortedBatches table<string, love.SpriteBatch> Static SpriteBatches for `staticPool` tiles.
---@field clusterMax table<integer, number> Propagated max sortY per cluster ID.
---@field supportAncestors table<integer, table<integer, boolean>> Transitive lower support clusters per cluster.
---@field columnRunsByCol table<integer, ColumnRun[]> Column runs indexed by 1-based column for O(1) cliff checks.
---@field staticPool RenderEntry[] Sorted once per `build()`.
---@field staticCount integer
---@field dynamicPool RenderEntry[] Reused per-frame pool for live Vessels/shadows/overhangs.
---@field dynamicCount integer
---@field dynamicSortScratch RenderEntry[] Trimmed scratch array for `table.sort` on `dynamicPool`.
---@field mergedPool RenderEntry[] O(S + D) linear merge output.
---@field mergedCount integer
---@field visiblePool RenderEntry[] Camera-culled slice of `mergedPool`.
---@field visibleCount integer
---@field lastBatchRunCount integer Number of `SpriteBatch:setDrawRange` submissions in the last `draw()`.
---@field editorGhost Vessel? Optional inactive Vessel rendered translucently inside the sorted stream as an editor preview.
---@field editorGhostAlpha number Opacity used for `editorGhost`.
---@field cullingEnabled boolean Toggle camera culling (default true; disable to verify order parity).
---@field batchingEnabled boolean Toggle `setDrawRange` batching (default true; disable to verify order parity).
local TileRenderer = {}
TileRenderer.__index = TileRenderer

local CULL_PADDING = 32

-- Small bump epsilon for surfaces sitting on a supporting cluster, and for cliff occlusion nudges.
local SUPPORT_BUMP_EPS = 0.001
local CLIFF_RULE_EPS = 0.0005

local PRIORITY_PROXY_SHADOW = 0.49
local PRIORITY_SHADOW = 0.5
local PRIORITY_PLATFORM = 1.5
local PRIORITY_HUSK = 2.0
local PRIORITY_OVERHANG = 2.0
local PRIORITY_VESSEL = 3.0
local PRIORITY_PREVIEW = 4.0

-- Static tile drawIds live in a dedicated negative range so they never collide with Vessel drawIds (> 0).
local nextStaticDrawId = 0

---Compare two merged-pass entries deterministically.
---Tie-breaking equal-depth static tiles by `tilesetOrder` maximizes `setDrawRange` run lengths.
---@param a RenderEntry
---@param b RenderEntry
---@return boolean
local function compareEntries(a, b)
    if a.effectiveSortY ~= b.effectiveSortY then
        return a.effectiveSortY < b.effectiveSortY
    end
    if a.depthSortY ~= b.depthSortY then
        return a.depthSortY < b.depthSortY
    end
    if a.typePriority ~= b.typePriority then
        return a.typePriority < b.typePriority
    end
    if a.tilesetOrder ~= b.tilesetOrder then
        return a.tilesetOrder < b.tilesetOrder
    end
    if a.sortY ~= b.sortY then
        return a.sortY < b.sortY
    end
    return a.drawId < b.drawId
end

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

---Collect transitive supporting cluster ancestors for every cluster.
---@param clusters CompiledCluster[]
---@return table<integer, table<integer, boolean>>
local function buildSupportAncestors(clusters)
    local ancestors = {}

    local function collect(id)
        if ancestors[id] then
            return ancestors[id]
        end
        local set = {}
        ancestors[id] = set
        local cluster = clusters[id]
        if cluster and cluster.supportClusterIds then
            for supportId in pairs(cluster.supportClusterIds) do
                set[supportId] = true
                local sub = collect(supportId)
                for ancId in pairs(sub) do
                    set[ancId] = true
                end
            end
        end
        return set
    end

    for i = 1, #clusters do
        collect(clusters[i].id)
    end
    return ancestors
end

---Compute propagated `clusterMax[C]` across support links so stacked clusters end after their supports.
---@param compiled CompiledMap
---@return table<integer, number>
local function computeClusterMax(compiled)
    local rawMax = {}
    local tiles = compiled.elevatedTiles
    for i = 1, #tiles do
        local tile = tiles[i]
        local cid = tile.clusterId
        if cid and (not rawMax[cid] or tile.sortY > rawMax[cid]) then
            rawMax[cid] = tile.sortY
        end
    end

    local resolved = {}
    local clusters = compiled.clusters

    local function resolve(id)
        if resolved[id] then
            return rawMax[id]
        end
        resolved[id] = true
        local maxY = rawMax[id] or 0
        local cluster = clusters[id]
        if cluster and cluster.supportClusterIds then
            for supportId in pairs(cluster.supportClusterIds) do
                local sMax = resolve(supportId)
                if sMax + SUPPORT_BUMP_EPS > maxY then
                    maxY = sMax + SUPPORT_BUMP_EPS
                end
            end
        end
        rawMax[id] = maxY
        return maxY
    end

    for i = 1, #clusters do
        resolve(clusters[i].id)
    end

    return rawMax
end

---Rebuild all static batches, `clusterMax`, column-run sort ranges, `SpriteBatch` slot indexes,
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

    self.clusterMax = computeClusterMax(compiled)
    self.supportAncestors = buildSupportAncestors(compiled.clusters)

    -- Reset column run bounds and index runs by column for O(1) per-actor lookup.
    local runsByCol = {}
    for i = 1, #compiled.columnRuns do
        local run = compiled.columnRuns[i]
        run.firstEffectiveSortY = nil
        run.lastEffectiveSortY = nil
        run.firstDepthSortY = nil
        run.lastDepthSortY = nil
        local bucket = runsByCol[run.col]
        if not bucket then
            bucket = {}
            runsByCol[run.col] = bucket
        end
        bucket[#bucket + 1] = run
    end
    self.columnRunsByCol = runsByCol

    local staticPool = {}
    local count = 0

    local elevatedTiles = compiled.elevatedTiles
    for i = 1, #elevatedTiles do
        local tile = elevatedTiles[i]
        local effectiveSortY = tile.sortY

        -- Stacked tiles (`base > 0`) share the same bumped `effectiveSortY` as actors standing on the
        -- supporting plateau, so they sort against those actors by ground-plane `depthSortY`.
        if tile.base > 0 and tile.supportClusterIds then
            for supportId in pairs(tile.supportClusterIds) do
                local bumped = (self.clusterMax[supportId] or 0) + SUPPORT_BUMP_EPS
                if bumped > effectiveSortY then
                    effectiveSortY = bumped
                end
            end
        end

        local depthSortY = tile.sortY
        local set = TileAtlas.getTileset(tile.tileset)

        local maskRole = nil
        local maskElevation = nil
        local maskGroupId = nil
        if tile.layer == "top" and tile.apex > 0 then
            maskRole = "cap"
            maskElevation = tile.elevation
            maskGroupId = tile.capGroupId or tile.clusterId or 0
        elseif tile.layer == "capBacking" then
            maskRole = "cap"
            maskElevation = tile.elevation
            maskGroupId = tile.receiverCapGroupId or tile.receiverClusterId or 0
        elseif tile.layer == "side" then
            maskRole = "wall"
        end

        nextStaticDrawId = nextStaticDrawId - 1
        count = count + 1
        staticPool[count] = {
            kind = "tile",
            drawId = nextStaticDrawId,
            sortY = tile.sortY,
            effectiveSortY = effectiveSortY,
            depthSortY = depthSortY,
            typePriority = tile.typePriority,
            tilesetOrder = set.order,
            tileset = tile.tileset,
            tileId = tile.tileId,
            x = tile.x,
            y = tile.y,
            width = tile.width,
            height = tile.height,
            clusterId = tile.clusterId,
            columnRun = tile.columnRun,
            maskRole = maskRole,
            maskElevation = maskElevation,
            maskGroupId = maskGroupId,
        }
    end

    local elevatedTerrain = compiled.elevatedTerrain or {}
    for i = 1, #elevatedTerrain do
        local tile = elevatedTerrain[i]
        local effectiveSortY = tile.sortY

        if tile.base > 0 and tile.supportClusterIds then
            for supportId in pairs(tile.supportClusterIds) do
                local bumped = (self.clusterMax[supportId] or 0) + SUPPORT_BUMP_EPS
                if bumped > effectiveSortY then
                    effectiveSortY = bumped
                end
            end
        end

        local set = TileAtlas.getTileset(tile.tileset)
        nextStaticDrawId = nextStaticDrawId - 1
        count = count + 1
        staticPool[count] = {
            kind = "tile",
            drawId = nextStaticDrawId,
            sortY = tile.sortY,
            effectiveSortY = effectiveSortY,
            depthSortY = tile.sortY,
            typePriority = tile.typePriority,
            tilesetOrder = set.order,
            tileset = tile.tileset,
            tileId = tile.tileId,
            x = tile.x,
            y = tile.y,
            width = tile.width,
            height = tile.height,
            clusterId = tile.clusterId,
            columnRun = tile.columnRun,
        }
    end

    local elevatedStickers = compiled.elevatedStickers
    for i = 1, #elevatedStickers do
        local sticker = elevatedStickers[i]
        local cid = sticker.clusterId
        local effectiveSortY = (cid and self.clusterMax[cid])
            and (self.clusterMax[cid] + SUPPORT_BUMP_EPS)
            or sticker.sortY
        local set = TileAtlas.getTileset(sticker.tileset)

        nextStaticDrawId = nextStaticDrawId - 1
        count = count + 1
        staticPool[count] = {
            kind = "tile",
            drawId = nextStaticDrawId,
            sortY = sticker.sortY,
            effectiveSortY = effectiveSortY,
            -- Flat decals on a plateau top always draw above the plateau cap and below actors/stacked blocks.
            depthSortY = -math.huge,
            typePriority = sticker.typePriority,
            tilesetOrder = set.order,
            tileset = sticker.tileset,
            tileId = sticker.tileId,
            x = sticker.x,
            y = sticker.y,
            width = sticker.width,
            height = sticker.height,
            clusterId = cid,
        }
    end

    if count > 1 then
        table.sort(staticPool, compareEntries)
    end

    self.staticPool = staticPool
    self.staticCount = count

    -- Count tiles per tileset so each static SpriteBatch is sized once.
    local countsByTileset = {}
    for i = 1, count do
        local entry = staticPool[i]
        local run = entry.columnRun
        if run then
            if not run.firstEffectiveSortY
                or entry.effectiveSortY < run.firstEffectiveSortY
                or (entry.effectiveSortY == run.firstEffectiveSortY and entry.depthSortY < run.firstDepthSortY)
            then
                run.firstEffectiveSortY = entry.effectiveSortY
                run.firstDepthSortY = entry.depthSortY
            end
            if not run.lastEffectiveSortY
                or entry.effectiveSortY > run.lastEffectiveSortY
                or (entry.effectiveSortY == run.lastEffectiveSortY and entry.depthSortY > run.lastDepthSortY)
            then
                run.lastEffectiveSortY = entry.effectiveSortY
                run.lastDepthSortY = entry.depthSortY
            end
        end
        countsByTileset[entry.tileset] = (countsByTileset[entry.tileset] or 0) + 1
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
    self.surfaceMask:build(self.compiled, self.staticPool, self.staticCount, self.groundBlock, platforms)
end

---Acquire a reusable `RenderEntry` slot from `self.dynamicPool`.
---@return RenderEntry
function TileRenderer:acquireDynamicEntry()
    self.dynamicCount = self.dynamicCount + 1
    local entry = self.dynamicPool[self.dynamicCount]
    if not entry then
        entry = {}
        self.dynamicPool[self.dynamicCount] = entry
    end
    return entry
end

---Compute support bump and Pass-2 cliff column occlusion for a dynamic sprite.
---@param sortY number
---@param spriteLeft number
---@param spriteRight number
---@param elevation number
---@param z number
---@param zHeight number
---@param supportId? integer
---@return number effectiveSortY
---@return number depthSortY
---@return ColumnRun? occludingRun
function TileRenderer:resolveDynamicSortKeys(sortY, spriteLeft, spriteRight, elevation, z, zHeight, supportId)
    local effectiveSortY = sortY
    local depthSortY = sortY

    if supportId and self.clusterMax[supportId] then
        effectiveSortY = self.clusterMax[supportId] + SUPPORT_BUMP_EPS
    end

    local compiled = self.compiled
    if not compiled then
        return effectiveSortY, depthSortY, nil
    end

    local worldZ = elevation + z
    local vesselTop = worldZ + zHeight
    local ancestors = supportId and self.supportAncestors[supportId] or nil

    local behindEff = nil
    local behindDepth = nil
    local behindRun = nil
    local frontEff = nil
    local frontDepth = nil
    local frontRun = nil

    local tileW = compiled.tileWidth
    local minCol = math.floor(spriteLeft / tileW) + 1
    local maxCol = math.floor(spriteRight / tileW) + 1
    local runsByCol = self.columnRunsByCol

    for col = minCol, maxCol do
        local runs = runsByCol[col]
        if runs then
            for i = 1, #runs do
                local run = runs[i]
                if run.firstEffectiveSortY
                    and run.clusterId ~= supportId
                    and not (ancestors and ancestors[run.clusterId])
                    and spriteRight > run.left
                    and spriteLeft < run.right
                    and run.elevation > worldZ
                    and run.bottom > sortY
                then
                    if sortY <= run.top or vesselTop <= run.elevation then
                        if run.firstEffectiveSortY == effectiveSortY then
                            -- Same supporting plateau: adjust `depthSortY` so we stay above the plateau cap.
                            local candDepth = run.firstDepthSortY - CLIFF_RULE_EPS
                            if not behindDepth or candDepth < behindDepth then
                                behindDepth = candDepth
                                behindRun = run
                            end
                        else
                            local candEff = run.firstEffectiveSortY - CLIFF_RULE_EPS
                            if not behindEff or candEff < behindEff then
                                behindEff = candEff
                                behindRun = run
                            end
                        end
                    else
                        if run.lastEffectiveSortY == effectiveSortY then
                            local candDepth = run.lastDepthSortY + CLIFF_RULE_EPS
                            if not frontDepth or candDepth > frontDepth then
                                frontDepth = candDepth
                                frontRun = run
                            end
                        else
                            local candEff = run.lastEffectiveSortY + CLIFF_RULE_EPS
                            if not frontEff or candEff > frontEff then
                                frontEff = candEff
                                frontRun = run
                            end
                        end
                    end
                end
            end
        end
    end

    local chosenRun = nil
    local coverEffY = nil
    local coverDepthY = nil
    if frontEff and frontEff > effectiveSortY then
        effectiveSortY = frontEff
        chosenRun = frontRun
    elseif frontDepth and frontDepth > depthSortY then
        depthSortY = frontDepth
        chosenRun = frontRun
    end
    if behindEff and behindEff < effectiveSortY then
        effectiveSortY = behindEff
        chosenRun = behindRun
        coverEffY = behindEff
        coverDepthY = depthSortY
    elseif behindDepth and behindDepth < depthSortY then
        depthSortY = behindDepth
        chosenRun = behindRun
        coverEffY = effectiveSortY
        coverDepthY = behindDepth
    end

    return effectiveSortY, depthSortY, chosenRun, coverEffY, coverDepthY
end

---Add a single Vessel (plus its optional shadow, overhang proxy shadows, and foreground overhang) to the dynamic pool.
---@param vessel? Vessel
---@param bodyPriority number
---@param previewAlpha? number Optional opacity override for translucent editor ghost previews.
---@param mapData? MapData Optional map data for overhang drop-shadow projection survey.
---@return nil
function TileRenderer:addVessel(vessel, bodyPriority, previewAlpha, mapData)
    if not vessel or vessel:isRemoved() then
        return
    end

    local isPlatform = vessel.platform ~= nil
    local effectivePriority = (isPlatform and not previewAlpha) and PRIORITY_PLATFORM or bodyPriority
    local sortY = vessel:getSortY()
    local originX = vessel.originX or (vessel.width / 2)
    local originY = vessel.originY or (vessel.height / 2)
    local drawX, drawY = vessel:getDrawPosition()
    local spriteLeft = drawX - originX * vessel.scale
    local spriteRight = spriteLeft + vessel.width * vessel.scale
    local spriteTop = drawY - originY * vessel.scale
    local spriteBottom = spriteTop + vessel.height * vessel.scale

    local effectiveSortY, depthSortY, cliffRun, coverEffY, coverDepthY = self:resolveDynamicSortKeys(
        sortY,
        spriteLeft,
        spriteRight,
        vessel.elevation,
        vessel.z,
        vessel.zHeight,
        vessel.supportId
    )

    local bodyEntry = self:acquireDynamicEntry()
    bodyEntry.kind = "vessel"
    bodyEntry.drawId = vessel.drawId
    bodyEntry.sortY = sortY
    bodyEntry.effectiveSortY = effectiveSortY
    bodyEntry.depthSortY = depthSortY
    bodyEntry.typePriority = effectivePriority
    bodyEntry.tilesetOrder = 0
    bodyEntry.tileset = nil
    bodyEntry.tileId = nil
    bodyEntry.batchSlot = nil
    bodyEntry.clusterId = vessel.supportId
    bodyEntry.columnRun = cliffRun
    bodyEntry.vessel = vessel
    bodyEntry.overhang = nil
    bodyEntry.ownerEntry = nil
    bodyEntry.isPlatform = isPlatform
    bodyEntry.spriteLeft = spriteLeft
    bodyEntry.spriteRight = spriteRight
    bodyEntry.spriteTop = spriteTop
    bodyEntry.spriteBottom = spriteBottom
    bodyEntry.coverEffY = coverEffY
    bodyEntry.coverDepthY = coverDepthY
    bodyEntry.shadowTargetElev = nil
    bodyEntry.shadowTargetCluster = nil
    bodyEntry.shadowProjectionDrop = nil
    bodyEntry.shadowCasterHeight = nil
    bodyEntry.previewAlpha = previewAlpha

    if vessel.shadow and not previewAlpha then
        local shadow = vessel.shadow
        local shadowW = shadow.sprite:getWidth() * shadow.scale
        local shadowH = shadow.sprite:getHeight() * shadow.scale
        local sx = vessel.x + shadow.offsetX
        local sy = vessel.y + shadow.offsetY
        local shadowSortY = sortY
        local shadowEffY = effectiveSortY
        local shadowDepthY = depthSortY
        -- Airborne vessels keep their shadow on the supporting surface (`z = 0`).
        if vessel.z > 0 then
            shadowEffY, shadowDepthY = self:resolveDynamicSortKeys(
                shadowSortY,
                sx - shadowW / 2,
                sx + shadowW / 2,
                vessel.elevation,
                0,
                1,
                vessel.supportId
            )
        end

        local shadowEntry = self:acquireDynamicEntry()
        shadowEntry.kind = "shadow"
        shadowEntry.drawId = vessel.drawId
        shadowEntry.sortY = shadowSortY
        shadowEntry.effectiveSortY = shadowEffY
        shadowEntry.depthSortY = shadowDepthY
        shadowEntry.typePriority = PRIORITY_SHADOW
        shadowEntry.tilesetOrder = 0
        shadowEntry.tileset = nil
        shadowEntry.tileId = nil
        shadowEntry.batchSlot = nil
        shadowEntry.clusterId = vessel.supportId
        shadowEntry.columnRun = nil
        shadowEntry.vessel = vessel
        shadowEntry.overhang = nil
        shadowEntry.ownerEntry = bodyEntry
        shadowEntry.isPlatform = false
        shadowEntry.spriteLeft = sx - shadowW / 2
        shadowEntry.spriteRight = sx + shadowW / 2
        shadowEntry.spriteTop = sy - vessel.elevation - shadowH / 2
        shadowEntry.spriteBottom = sy - vessel.elevation + shadowH / 2
        shadowEntry.coverEffY = nil
        shadowEntry.coverDepthY = nil
        shadowEntry.shadowTargetElev = nil
        shadowEntry.shadowTargetCluster = nil
        shadowEntry.shadowProjectionDrop = nil
        shadowEntry.shadowCasterHeight = nil
        shadowEntry.previewAlpha = nil

        -- Overhang drop-shadow projection: when an elevated Vessel's shadow hangs over a lower surface,
        -- emit a pooled proxyShadow projected down onto each distinct lower receiver.
        if self.shadowMaskEnabled and vessel.elevation > 0 and mapData then
            local hw = shadowW / 2
            local hh = shadowH / 2
            local samples = {
                { sx - hw, sy - hh },
                { sx + hw, sy - hh },
                { sx - hw, sy + hh },
                { sx + hw, sy + hh },
                { sx, sy - hh },
                { sx, sy + hh },
                { sx - hw, sy },
                { sx + hw, sy },
            }
            local clusterCapGroup = self.compiled and self.compiled.clusterCapGroup or nil
            local seen = nil
            for si = 1, 8 do
                local px, py = samples[si][1], samples[si][2]
                local lowerElev, lowerCid = mapData:surfaceAtPoint(px, py, vessel.elevation, vessel.elevation)
                if lowerElev < vessel.elevation then
                    local lowerGroup = (lowerElev > 0 and lowerCid and clusterCapGroup)
                        and (clusterCapGroup[lowerCid] or lowerCid)
                        or 0
                    local key = lowerElev * 65536 + lowerGroup
                    if not seen then
                        seen = {}
                    end
                    if not seen[key] then
                        seen[key] = true
                        local proxyEffY = shadowSortY
                        if lowerCid and self.clusterMax[lowerCid] then
                            proxyEffY = self.clusterMax[lowerCid] + SUPPORT_BUMP_EPS
                        end
                        local proxyEntry = self:acquireDynamicEntry()
                        proxyEntry.kind = "proxyShadow"
                        proxyEntry.drawId = vessel.drawId
                        proxyEntry.sortY = shadowSortY
                        proxyEntry.effectiveSortY = proxyEffY
                        proxyEntry.depthSortY = shadowSortY
                        proxyEntry.typePriority = PRIORITY_PROXY_SHADOW
                        proxyEntry.tilesetOrder = 0
                        proxyEntry.tileset = nil
                        proxyEntry.tileId = nil
                        proxyEntry.batchSlot = nil
                        proxyEntry.clusterId = lowerCid
                        proxyEntry.columnRun = nil
                        proxyEntry.vessel = vessel
                        proxyEntry.overhang = nil
                        proxyEntry.ownerEntry = nil
                        proxyEntry.isPlatform = false
                        proxyEntry.spriteLeft = sx - hw
                        proxyEntry.spriteRight = sx + hw
                        proxyEntry.spriteTop = sy - lowerElev - hh
                        proxyEntry.spriteBottom = sy - lowerElev + hh
                        proxyEntry.coverEffY = nil
                        proxyEntry.coverDepthY = nil
                        proxyEntry.shadowTargetElev = lowerElev
                        proxyEntry.shadowTargetCluster = lowerGroup
                        proxyEntry.shadowProjectionDrop = vessel.elevation - lowerElev
                        proxyEntry.shadowCasterHeight = vessel.elevation
                        proxyEntry.previewAlpha = nil
                    end
                end
            end
        end
    end

    local overhang = vessel.overhang
    if overhang then
        local overhangSortY = overhang:getSortY()
        local imgW = overhang.sprite:getWidth()
        local imgH = overhang.sprite:getHeight()
        local ohOriginX = vessel.originX or (imgW / 2)
        local ohOriginY = vessel.originY or (imgH / 2)
        local ohLeft = drawX - ohOriginX * vessel.scale
        local ohRight = ohLeft + imgW * vessel.scale
        local ohTop = drawY - ohOriginY * vessel.scale
        local ohBottom = ohTop + imgH * vessel.scale

        local ohEffY, ohDepthY, ohRun, ohCoverEffY, ohCoverDepthY = self:resolveDynamicSortKeys(
            overhangSortY,
            ohLeft,
            ohRight,
            vessel.elevation,
            vessel.z,
            vessel.zHeight,
            vessel.supportId
        )

        local ohEntry = self:acquireDynamicEntry()
        ohEntry.kind = "overhang"
        ohEntry.drawId = overhang.drawId
        ohEntry.sortY = overhangSortY
        ohEntry.effectiveSortY = ohEffY
        ohEntry.depthSortY = ohDepthY
        ohEntry.typePriority = previewAlpha and PRIORITY_PREVIEW or PRIORITY_OVERHANG
        ohEntry.tilesetOrder = 0
        ohEntry.tileset = nil
        ohEntry.tileId = nil
        ohEntry.batchSlot = nil
        ohEntry.clusterId = vessel.supportId
        ohEntry.columnRun = ohRun
        ohEntry.vessel = vessel
        ohEntry.overhang = overhang
        ohEntry.ownerEntry = nil
        ohEntry.isPlatform = false
        ohEntry.spriteLeft = ohLeft
        ohEntry.spriteRight = ohRight
        ohEntry.spriteTop = ohTop
        ohEntry.spriteBottom = ohBottom
        ohEntry.coverEffY = ohCoverEffY
        ohEntry.coverDepthY = ohCoverDepthY
        ohEntry.shadowTargetElev = nil
        ohEntry.shadowTargetCluster = nil
        ohEntry.shadowProjectionDrop = nil
        ohEntry.shadowCasterHeight = nil
        ohEntry.previewAlpha = previewAlpha
    end
end

---Add an array of Vessels to the dynamic pool.
---@param vessels Vessel[]
---@param bodyPriority number
---@param mapData? MapData
---@return nil
function TileRenderer:addVessels(vessels, bodyPriority, mapData)
    for i = 1, #vessels do
        self:addVessel(vessels[i], bodyPriority, nil, mapData)
    end
end

---Return true when two dynamic RenderEntries have overlapping projected screen bounding boxes.
---@param a RenderEntry
---@param b RenderEntry
---@return boolean
local function screenBoxesOverlap(a, b)
    return a.spriteRight > b.spriteLeft
        and a.spriteLeft < b.spriteRight
        and a.spriteBottom > b.spriteTop
        and a.spriteTop < b.spriteBottom
end

---Run Milestone-6 dynamic occlusion passes on `dynamicPool[1..dynamicCount]`:
---  1. Platform decks (ascending elevation): force underneath actors behind the deck and on/above actors after it.
---  2. Pairwise overlap pass ordered by `(sortY, typePriority)` with `coverTile` veto against cliff columns.
---  3. Clamp primary Vessel shadows so they never draw in front of their owner.
---@return nil
function TileRenderer:resolveDynamicOcclusion()
    local dPool = self.dynamicPool
    local dCount = self.dynamicCount
    if dCount <= 1 then
        return
    end

    -- 1. Platform ordering pass (ascending deck elevation)
    local platforms = {}
    for i = 1, dCount do
        if dPool[i].isPlatform then
            platforms[#platforms + 1] = dPool[i]
        end
    end

    if #platforms > 0 then
        table.sort(platforms, function(a, b)
            if a.vessel.elevation ~= b.vessel.elevation then
                return a.vessel.elevation < b.vessel.elevation
            end
            return a.drawId < b.drawId
        end)

        for pi = 1, #platforms do
            local platEntry = platforms[pi]
            local platVessel = platEntry.vessel
            local plat = platVessel.platform
            local deckZ = platVessel.elevation
            local pLeft = platVessel.x - plat.width / 2
            local pRight = platVessel.x + plat.width / 2
            local pTop = platVessel.y - plat.height / 2
            local pBottom = platVessel.y + plat.height / 2

            -- Sub-pass A: ensure platform draws AFTER actors strictly underneath its footprint.
            for i = 1, dCount do
                local e = dPool[i]
                if not e.isPlatform then
                    local eZ
                    if e.kind == "shadow" then
                        eZ = e.vessel.elevation
                    elseif e.kind == "proxyShadow" then
                        eZ = e.shadowTargetElev or 0
                    else
                        eZ = e.vessel.elevation + e.vessel.z
                    end

                    if eZ < deckZ then
                        local inDeck = e.vessel.x >= pLeft
                            and e.vessel.x < pRight
                            and e.vessel.y >= pTop
                            and e.vessel.y < pBottom
                        local overlapsNorth = e.sortY <= pBottom and screenBoxesOverlap(e, platEntry)
                        if (inDeck or overlapsNorth) and platEntry.effectiveSortY <= e.effectiveSortY then
                            platEntry.effectiveSortY = e.effectiveSortY + CLIFF_RULE_EPS
                        end
                    end
                end
            end

            -- Sub-pass B: ensure actors (and their shadows) on or above the deck draw AFTER the platform.
            for i = 1, dCount do
                local e = dPool[i]
                if not e.isPlatform then
                    local eZ
                    if e.kind == "shadow" then
                        eZ = e.vessel.elevation
                    elseif e.kind == "proxyShadow" then
                        eZ = e.shadowTargetElev or 0
                    else
                        eZ = e.vessel.elevation + e.vessel.z
                    end

                    if eZ >= deckZ then
                        local onDeck = e.vessel.x >= pLeft - 6
                            and e.vessel.x <= pRight + 6
                            and e.vessel.y >= pTop - 6
                            and e.vessel.y <= pBottom + 6
                        if (onDeck or screenBoxesOverlap(e, platEntry)) and e.effectiveSortY <= platEntry.effectiveSortY then
                            local proposedEff = platEntry.effectiveSortY + SUPPORT_BUMP_EPS
                            local vetoed = e.coverEffY ~= nil
                                and (
                                    proposedEff > e.coverEffY
                                    or (proposedEff == e.coverEffY and e.sortY > e.coverDepthY)
                                )
                            if not vetoed then
                                e.effectiveSortY = proposedEff
                                e.depthSortY = e.sortY
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2. Pairwise dynamic overlap resolution with `coverTile` veto
    local bodies = {}
    for i = 1, dCount do
        local e = dPool[i]
        if (e.kind == "vessel" or e.kind == "overhang") and not e.isPlatform then
            bodies[#bodies + 1] = e
        end
    end

    if #bodies > 1 then
        table.sort(bodies, function(a, b)
            if a.sortY ~= b.sortY then
                return a.sortY < b.sortY
            end
            if a.typePriority ~= b.typePriority then
                return a.typePriority < b.typePriority
            end
            return a.drawId < b.drawId
        end)

        for i = 1, #bodies - 1 do
            local back = bodies[i]
            local backZ = back.vessel.elevation + back.vessel.z
            for j = i + 1, #bodies do
                local front = bodies[j]
                local frontZ = front.vessel.elevation + front.vessel.z
                if front.vessel ~= back.vessel
                    and screenBoxesOverlap(back, front)
                    and frontZ >= backZ
                    and compareEntries(front, back)
                then
                    local proposedEff = back.effectiveSortY
                    local proposedDepth = math.max(front.depthSortY, back.depthSortY + CLIFF_RULE_EPS)
                    local vetoed = front.coverEffY ~= nil
                        and (
                            proposedEff > front.coverEffY
                            or (proposedEff == front.coverEffY and proposedDepth > front.coverDepthY)
                        )
                    if not vetoed then
                        front.effectiveSortY = proposedEff
                        front.depthSortY = proposedDepth
                    end
                end
            end
        end
    end

    -- 3. Primary shadow clamp: a Vessel's own shadow never draws in front of its owner.
    for i = 1, dCount do
        local e = dPool[i]
        if e.kind == "shadow" and e.ownerEntry then
            local owner = e.ownerEntry
            if compareEntries(owner, e) then
                e.effectiveSortY = owner.effectiveSortY
                e.depthSortY = owner.depthSortY
            end
        end
    end
end

---Sort `dynamicPool[1..dynamicCount]` using a trimmed scratch array so stale tail slots are ignored.
---@return nil
function TileRenderer:sortDynamic()
    local count = self.dynamicCount
    local scratch = self.dynamicSortScratch
    for i = 1, count do
        scratch[i] = self.dynamicPool[i]
    end
    for i = count + 1, #scratch do
        scratch[i] = nil
    end
    if count > 1 then
        table.sort(scratch, compareEntries)
    end
    for i = 1, count do
        self.dynamicPool[i] = scratch[i]
    end
end

---O(S + D) linear two-pointer merge of sorted `staticPool` and sorted `dynamicPool` into `mergedPool`.
---@return nil
function TileRenderer:mergePools()
    local sPool, sCount = self.staticPool, self.staticCount
    local dPool, dCount = self.dynamicPool, self.dynamicCount
    local mPool = self.mergedPool

    local si, di, mi = 1, 1, 0
    while si <= sCount and di <= dCount do
        mi = mi + 1
        if compareEntries(sPool[si], dPool[di]) then
            mPool[mi] = sPool[si]
            si = si + 1
        else
            mPool[mi] = dPool[di]
            di = di + 1
        end
    end

    while si <= sCount do
        mi = mi + 1
        mPool[mi] = sPool[si]
        si = si + 1
    end

    while di <= dCount do
        mi = mi + 1
        mPool[mi] = dPool[di]
        di = di + 1
    end

    for i = mi + 1, #mPool do
        mPool[i] = nil
    end
    self.mergedCount = mi
end

---Cull tile entries in `mergedPool` against padded camera bounds into `visiblePool`.
---@param minX number
---@param minY number
---@param maxX number
---@param maxY number
---@return nil
function TileRenderer:buildVisiblePool(minX, minY, maxX, maxY)
    local mPool = self.mergedPool
    local mCount = self.mergedCount
    local vPool = self.visiblePool
    local vCount = 0

    if not self.cullingEnabled then
        for i = 1, mCount do
            vCount = vCount + 1
            vPool[vCount] = mPool[i]
        end
    else
        local padMinX = minX - CULL_PADDING
        local padMinY = minY - CULL_PADDING
        local padMaxX = maxX + CULL_PADDING
        local padMaxY = maxY + CULL_PADDING

        for i = 1, mCount do
            local entry = mPool[i]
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

---Render all three passes (flat ground, merged Y-sorted stream, flat overhead) for `realm`.
---@param realm Realm
---@param camMinX number
---@param camMinY number
---@param camMaxX number
---@param camMaxY number
---@return nil
function TileRenderer:draw(realm, camMinX, camMinY, camMaxX, camMaxY)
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

        -- Pass 2: gather live Vessels, resolve platform/pairwise occlusion, merge with static elevated pool, cull, and submit runs.
        self.dynamicCount = 0
        local mapData = realm.mapData
        self:addVessel(realm.player, PRIORITY_VESSEL, nil, mapData)
        self:addVessels(realm.husks, PRIORITY_HUSK, mapData)
        self:addVessels(realm.souls, PRIORITY_VESSEL, mapData)
        self:addVessels(realm.projectiles, PRIORITY_VESSEL, mapData)
        if self.editorGhost then
            self:addVessel(self.editorGhost, PRIORITY_PREVIEW, self.editorGhostAlpha)
        end

        self:resolveDynamicOcclusion()
        self:sortDynamic()
        self:mergePools()
        self:buildVisiblePool(camMinX, camMinY, camMaxX, camMaxY)

        local vPool = self.visiblePool
        local vCount = self.visibleCount
        local batchRunCount = 0

        local maskTex = self.shadowMaskEnabled and self.surfaceMask:getTexture() or nil
        local shadowShader = maskTex and GShaders.shadowMask or nil
        local shadowShaderPrimed = false
        local shadowShaderActive = false
        local lastTargetHeight = nil
        local lastTargetCluster = nil
        local lastProjectionDrop = nil
        local lastCasterHeight = nil
        local clusterCapGroup = self.compiled and self.compiled.clusterCapGroup or nil

        local i = 1
        while i <= vCount do
            local entry = vPool[i]
            local isShadow = entry.kind == "shadow" or entry.kind == "proxyShadow"
            if not isShadow and shadowShaderActive then
                love.graphics.setShader()
                shadowShaderActive = false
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
                if shadowShader then
                    if not shadowShaderPrimed then
                        local originX, originY, maskW, maskH = self.surfaceMask:getBounds()
                        local worldOffsetX, worldOffsetY, invScale = Lens.getShaderTransform()
                        shadowShader:send("uSurfaceMask", maskTex)
                        shadowShader:send("uMaskOrigin", { originX, originY })
                        shadowShader:send("uMaskInvSize", { 1 / maskW, 1 / maskH })
                        shadowShader:send("uCamWorldOffset", { worldOffsetX, worldOffsetY })
                        shadowShader:send("uCamInvScale", invScale)
                        shadowShader:send("uGroundVoid", self.surfaceMask.groundVoid and 1 or 0)
                        shadowShaderPrimed = true
                    end
                    if not shadowShaderActive then
                        love.graphics.setShader(shadowShader)
                        shadowShaderActive = true
                    end

                    local targetHeight, targetCluster, projectionDrop, casterHeight
                    if entry.kind == "proxyShadow" then
                        targetHeight = entry.shadowTargetElev or 0
                        targetCluster = entry.shadowTargetCluster or 0
                        projectionDrop = entry.shadowProjectionDrop or 0
                        casterHeight = entry.shadowCasterHeight or 0
                    else
                        targetHeight = entry.vessel.elevation or 0
                        local supportId = entry.vessel.supportId
                        targetCluster = (targetHeight > 0 and supportId and clusterCapGroup)
                            and (clusterCapGroup[supportId] or supportId)
                            or 0
                        projectionDrop = 0
                        casterHeight = targetHeight
                    end

                    if targetHeight ~= lastTargetHeight then
                        shadowShader:send("uTargetHeight", targetHeight)
                        lastTargetHeight = targetHeight
                    end
                    if targetCluster ~= lastTargetCluster then
                        shadowShader:send("uTargetCluster", targetCluster)
                        lastTargetCluster = targetCluster
                    end
                    if projectionDrop ~= lastProjectionDrop then
                        shadowShader:send("uProjectionDrop", projectionDrop)
                        lastProjectionDrop = projectionDrop
                    end
                    if casterHeight ~= lastCasterHeight then
                        shadowShader:send("uCasterHeight", casterHeight)
                        lastCasterHeight = casterHeight
                    end
                end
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

        if shadowShaderActive then
            love.graphics.setShader()
        end

        self.lastBatchRunCount = batchRunCount

        -- Pass 3: overhead flat layer (always above elevated geometry and Vessels).
        for k = 1, #self.overheadBatches do
            love.graphics.draw(self.overheadBatches[k].batch, 0, 0)
        end
    end)
end

---Attach (or clear with `nil`) a translucent editor ghost Vessel rendered inside the Y-sorted stream.
---@param vessel? Vessel
---@param alpha? number Opacity in [0, 1] (defaults to 0.5).
---@return nil
function TileRenderer:setEditorGhost(vessel, alpha)
    self.editorGhost = vessel
    self.editorGhostAlpha = alpha or 0.5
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
    return self.mergedPool, self.mergedCount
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
    self.flatGroundBatches = {}
    self.flatTerrainBatches = {}
    self.flatStickerBatches = {}
    self.overheadBatches = {}
    self.sortedBatches = {}
    self.surfaceMask:clear()
    self.clusterMax = {}
    self.supportAncestors = {}
    self.columnRunsByCol = {}
    self.staticPool = {}
    self.staticCount = 0
    self.dynamicCount = 0
    self.mergedCount = 0
    self.visibleCount = 0
    self.lastBatchRunCount = 0
    self.editorGhost = nil
    for i = 1, #self.mergedPool do
        self.mergedPool[i] = nil
    end
    for i = 1, #self.visiblePool do
        self.visiblePool[i] = nil
    end
end

---Create a new `TileRenderer`.
---@return TileRenderer
function TileRenderer.new()
    local self = setmetatable({}, TileRenderer)
    self.compiled = nil
    self.flatGroundBatches = {}
    self.flatTerrainBatches = {}
    self.flatStickerBatches = {}
    self.overheadBatches = {}
    self.sortedBatches = {}
    self.surfaceMask = SurfaceMask.new()
    self.shadowMaskEnabled = true
    self.clusterMax = {}
    self.supportAncestors = {}
    self.columnRunsByCol = {}
    self.staticPool = {}
    self.staticCount = 0
    self.dynamicPool = {}
    self.dynamicCount = 0
    self.dynamicSortScratch = {}
    self.mergedPool = {}
    self.mergedCount = 0
    self.visiblePool = {}
    self.visibleCount = 0
    self.lastBatchRunCount = 0
    self.editorGhost = nil
    self.editorGhostAlpha = 0.5
    self.cullingEnabled = true
    self.batchingEnabled = true
    return self
end

return TileRenderer
