---Height-aware depth sorter for Pass 2 of custom tilemap rendering.
---Pre-sorts static elevated tiles once per map build, keeps all renderer-owned column-run sort bounds
---in its own tables (never mutating `CompiledMap`), resolves per-frame dynamic sort keys and
---occlusion rules (support bump, cliff column rules, platform decks, pairwise overlap with cliff-cover
---veto, primary shadow clamp), and merges static + dynamic streams in O(S + D).

local drawLayers = require("src.realm.drawLayers")
local shadowProjection = require("src.realm.shadowProjection")

---@class ColumnRunSortRange
---@field firstEffectiveSortY? number
---@field lastEffectiveSortY? number
---@field firstDepthSortY? number
---@field lastDepthSortY? number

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

---@class DepthSorter
---@field compiled CompiledMap? Last compiled map data.
---@field clusterMax table<integer, number> Propagated max sortY per cluster ID.
---@field supportAncestors table<integer, table<integer, boolean>> Transitive lower support clusters per cluster.
---@field columnRunsByCol table<integer, ColumnRun[]> Column runs indexed by 1-based column for O(1) cliff checks.
---@field columnRunRanges table<ColumnRun, ColumnRunSortRange> Sorter-owned sort ranges per `ColumnRun`.
---@field staticPool RenderEntry[] Sorted once per `buildStatic()`.
---@field staticCount integer
---@field dynamicPool RenderEntry[] Reused per-frame pool for live Vessels/shadows/overhangs.
---@field dynamicCount integer
---@field dynamicSortScratch RenderEntry[] Trimmed scratch array for large `table.sort` fallback.
---@field mergedPool RenderEntry[] O(S + D) linear merge output.
---@field mergedCount integer
local DepthSorter = {}
DepthSorter.__index = DepthSorter

local PRIORITY = drawLayers.PRIORITY
local SUPPORT_BUMP_EPS = drawLayers.SUPPORT_BUMP_EPS
local CLIFF_RULE_EPS = drawLayers.CLIFF_RULE_EPS
local PLATFORM_DECK_MARGIN_PX = drawLayers.PLATFORM_DECK_MARGIN_PX
local DECAL_DEPTH_SORT_Y = drawLayers.DECAL_DEPTH_SORT_Y

-- Threshold below which in-place insertion sort beats `table.sort` scratch copy on nearly-sorted dynamic lists.
local INSERTION_SORT_MAX = 64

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

---Return the effective elevation in pixels used for platform-vs-entry vertical comparison.
---@param entry RenderEntry
---@return number
local function getEntryVerticalZ(entry)
    if entry.kind == "shadow" then
        return entry.vessel.elevation
    elseif entry.kind == "proxyShadow" then
        return entry.shadowTargetElev or 0
    end
    return entry.vessel.elevation + entry.vessel.z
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

---Pre-sort all static elevated tiles, elevated terrain, and elevated stickers from `compiled`
---and compute sorter-owned column-run sort bounds without mutating `compiled`.
---@param compiled CompiledMap
---@return RenderEntry[] staticPool
---@return integer staticCount
function DepthSorter:buildStatic(compiled)
    self.compiled = compiled
    self.clusterMax = computeClusterMax(compiled)
    self.supportAncestors = buildSupportAncestors(compiled.clusters)

    local runsByCol = {}
    local runRanges = {}
    for i = 1, #compiled.columnRuns do
        local run = compiled.columnRuns[i]
        runRanges[run] = {
            firstEffectiveSortY = nil,
            lastEffectiveSortY = nil,
            firstDepthSortY = nil,
            lastDepthSortY = nil,
        }
        local bucket = runsByCol[run.col]
        if not bucket then
            bucket = {}
            runsByCol[run.col] = bucket
        end
        bucket[#bucket + 1] = run
    end
    self.columnRunsByCol = runsByCol
    self.columnRunRanges = runRanges

    local staticPool = {}
    local count = 0

    local elevatedTiles = compiled.elevatedTiles
    for i = 1, #elevatedTiles do
        local tile = elevatedTiles[i]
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
            depthSortY = DECAL_DEPTH_SORT_Y,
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

    -- Record first/last sort bounds per `ColumnRun` inside `self.columnRunRanges` (never on `ColumnRun`).
    for i = 1, count do
        local entry = staticPool[i]
        local run = entry.columnRun
        if run then
            local range = runRanges[run]
            if not range.firstEffectiveSortY
                or entry.effectiveSortY < range.firstEffectiveSortY
                or (entry.effectiveSortY == range.firstEffectiveSortY and entry.depthSortY < range.firstDepthSortY)
            then
                range.firstEffectiveSortY = entry.effectiveSortY
                range.firstDepthSortY = entry.depthSortY
            end
            if not range.lastEffectiveSortY
                or entry.effectiveSortY > range.lastEffectiveSortY
                or (entry.effectiveSortY == range.lastEffectiveSortY and entry.depthSortY > range.lastDepthSortY)
            then
                range.lastEffectiveSortY = entry.effectiveSortY
                range.lastDepthSortY = entry.depthSortY
            end
        end
    end

    self.staticPool = staticPool
    self.staticCount = count
    return staticPool, count
end

---Reset dynamic pool count before gathering a new frame's dynamic entries.
---@return nil
function DepthSorter:beginDynamicFrame()
    self.dynamicCount = 0
end

---Acquire a cleanly reset `RenderEntry` slot from `self.dynamicPool`.
---All optional dynamic fields are cleared in one place so pooled entries never carry stale data across frames.
---@param kind "vessel"|"shadow"|"proxyShadow"|"overhang"
---@param drawId integer
---@param sortY number
---@param effectiveSortY number
---@param depthSortY number
---@param typePriority number
---@param vessel Vessel
---@return RenderEntry
function DepthSorter:acquireDynamicEntry(kind, drawId, sortY, effectiveSortY, depthSortY, typePriority, vessel)
    self.dynamicCount = self.dynamicCount + 1
    local entry = self.dynamicPool[self.dynamicCount]
    if not entry then
        entry = {}
        self.dynamicPool[self.dynamicCount] = entry
    end

    entry.kind = kind
    entry.drawId = drawId
    entry.sortY = sortY
    entry.effectiveSortY = effectiveSortY
    entry.depthSortY = depthSortY
    entry.typePriority = typePriority
    entry.tilesetOrder = 0
    entry.tileset = nil
    entry.tileId = nil
    entry.batchSlot = nil
    entry.clusterId = nil
    entry.columnRun = nil
    entry.vessel = vessel
    entry.overhang = nil
    entry.ownerEntry = nil
    entry.isPlatform = false
    entry.spriteLeft = nil
    entry.spriteRight = nil
    entry.spriteTop = nil
    entry.spriteBottom = nil
    entry.coverEffY = nil
    entry.coverDepthY = nil
    entry.shadowTargetElev = nil
    entry.shadowTargetCluster = nil
    entry.shadowProjectionDrop = nil
    entry.shadowCasterHeight = nil
    entry.previewAlpha = nil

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
---@return number? coverEffY Cliff-cover `effectiveSortY` ceiling when forced behind a cliff.
---@return number? coverDepthY Cliff-cover `depthSortY` ceiling when forced behind a cliff.
function DepthSorter:resolveDynamicSortKeys(sortY, spriteLeft, spriteRight, elevation, z, zHeight, supportId)
    local effectiveSortY = sortY
    local depthSortY = sortY

    if supportId and self.clusterMax[supportId] then
        effectiveSortY = self.clusterMax[supportId] + SUPPORT_BUMP_EPS
    end

    local compiled = self.compiled
    if not compiled then
        return effectiveSortY, depthSortY, nil, nil, nil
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
    local runRanges = self.columnRunRanges

    for col = minCol, maxCol do
        local runs = runsByCol[col]
        if runs then
            for i = 1, #runs do
                local run = runs[i]
                local range = runRanges[run]
                if range
                    and range.firstEffectiveSortY
                    and run.clusterId ~= supportId
                    and not (ancestors and ancestors[run.clusterId])
                    and spriteRight > run.left
                    and spriteLeft < run.right
                    and run.elevation > worldZ
                    and run.bottom > sortY
                then
                    if sortY <= run.top or vesselTop <= run.elevation then
                        if range.firstEffectiveSortY == effectiveSortY then
                            local candDepth = range.firstDepthSortY - CLIFF_RULE_EPS
                            if not behindDepth or candDepth < behindDepth then
                                behindDepth = candDepth
                                behindRun = run
                            end
                        else
                            local candEff = range.firstEffectiveSortY - CLIFF_RULE_EPS
                            if not behindEff or candEff < behindEff then
                                behindEff = candEff
                                behindRun = run
                            end
                        end
                    else
                        if range.lastEffectiveSortY == effectiveSortY then
                            local candDepth = range.lastDepthSortY + CLIFF_RULE_EPS
                            if not frontDepth or candDepth > frontDepth then
                                frontDepth = candDepth
                                frontRun = run
                            end
                        else
                            local candEff = range.lastEffectiveSortY + CLIFF_RULE_EPS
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
---@param previewAlpha? number Optional opacity override for translucent editor ghosts.
---@param mapQuery? MapQuery Optional map query for overhang drop-shadow projection survey.
---@param shadowMaskEnabled? boolean Whether overhang proxy shadows should be projected.
---@return nil
function DepthSorter:addVessel(vessel, bodyPriority, previewAlpha, mapQuery, shadowMaskEnabled)
    if not vessel or vessel:isRemoved() then
        return
    end

    local isPlatform = vessel.platform ~= nil
    local effectivePriority = (isPlatform and not previewAlpha) and PRIORITY.PLATFORM or bodyPriority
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

    local bodyEntry = self:acquireDynamicEntry(
        "vessel",
        vessel.drawId,
        sortY,
        effectiveSortY,
        depthSortY,
        effectivePriority,
        vessel
    )
    bodyEntry.clusterId = vessel.supportId
    bodyEntry.columnRun = cliffRun
    bodyEntry.isPlatform = isPlatform
    bodyEntry.spriteLeft = spriteLeft
    bodyEntry.spriteRight = spriteRight
    bodyEntry.spriteTop = spriteTop
    bodyEntry.spriteBottom = spriteBottom
    bodyEntry.coverEffY = coverEffY
    bodyEntry.coverDepthY = coverDepthY
    bodyEntry.previewAlpha = previewAlpha

    if vessel.shadow and not previewAlpha then
        local shadow = vessel.shadow
        local shadowW = shadow.sprite:getWidth() * shadow.scale
        local shadowH = shadow.sprite:getHeight() * shadow.scale
        local hw = shadowW / 2
        local hh = shadowH / 2
        local sx = vessel.x + shadow.offsetX
        local sy = vessel.y + shadow.offsetY
        local shadowSortY = sortY
        local shadowEffY = effectiveSortY
        local shadowDepthY = depthSortY

        -- Airborne vessels keep their shadow anchored on the supporting surface (`z = 0`).
        if vessel.z > 0 then
            shadowEffY, shadowDepthY = self:resolveDynamicSortKeys(
                shadowSortY,
                sx - hw,
                sx + hw,
                vessel.elevation,
                0,
                1,
                vessel.supportId
            )
        end

        local shadowEntry = self:acquireDynamicEntry(
            "shadow",
            vessel.drawId,
            shadowSortY,
            shadowEffY,
            shadowDepthY,
            PRIORITY.SHADOW,
            vessel
        )
        shadowEntry.clusterId = vessel.supportId
        shadowEntry.ownerEntry = bodyEntry
        shadowEntry.spriteLeft = sx - hw
        shadowEntry.spriteRight = sx + hw
        shadowEntry.spriteTop = sy - vessel.elevation - hh
        shadowEntry.spriteBottom = sy - vessel.elevation + hh

        if shadowMaskEnabled and vessel.elevation > 0 and mapQuery then
            local clusterCapGroup = self.compiled and self.compiled.clusterCapGroup or nil
            local targets, targetCount = shadowProjection.collectOverhangTargets(
                mapQuery,
                clusterCapGroup,
                sx,
                sy,
                hw,
                hh,
                vessel.elevation
            )
            for ti = 1, targetCount do
                local target = targets[ti]
                local proxyEffY = shadowSortY
                if target.clusterId and self.clusterMax[target.clusterId] then
                    proxyEffY = self.clusterMax[target.clusterId] + SUPPORT_BUMP_EPS
                end
                local proxyEntry = self:acquireDynamicEntry(
                    "proxyShadow",
                    vessel.drawId,
                    shadowSortY,
                    proxyEffY,
                    shadowSortY,
                    PRIORITY.PROXY_SHADOW,
                    vessel
                )
                proxyEntry.clusterId = target.clusterId
                proxyEntry.spriteLeft = sx - hw
                proxyEntry.spriteRight = sx + hw
                proxyEntry.spriteTop = sy - target.elevation - hh
                proxyEntry.spriteBottom = sy - target.elevation + hh
                proxyEntry.shadowTargetElev = target.elevation
                proxyEntry.shadowTargetCluster = target.capGroupId
                proxyEntry.shadowProjectionDrop = target.drop
                proxyEntry.shadowCasterHeight = vessel.elevation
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

        local ohEntry = self:acquireDynamicEntry(
            "overhang",
            overhang.drawId,
            overhangSortY,
            ohEffY,
            ohDepthY,
            previewAlpha and PRIORITY.PREVIEW or PRIORITY.OVERHANG,
            vessel
        )
        ohEntry.clusterId = vessel.supportId
        ohEntry.columnRun = ohRun
        ohEntry.overhang = overhang
        ohEntry.spriteLeft = ohLeft
        ohEntry.spriteRight = ohRight
        ohEntry.spriteTop = ohTop
        ohEntry.spriteBottom = ohBottom
        ohEntry.coverEffY = ohCoverEffY
        ohEntry.coverDepthY = ohCoverDepthY
        ohEntry.previewAlpha = previewAlpha
    end
end

---Run dynamic occlusion passes on `dynamicPool[1..dynamicCount]`:
---  1. Platform decks (ascending elevation): force underneath actors behind the deck and on/above actors after it.
---  2. Pairwise overlap pass ordered by `(sortY, typePriority)` with cliff-cover veto.
---  3. Clamp primary Vessel shadows so they never draw in front of their owner.
---@return nil
function DepthSorter:resolveDynamicOcclusion()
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
                if not e.isPlatform and getEntryVerticalZ(e) < deckZ then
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

            -- Sub-pass B: ensure actors (and their shadows) on or above the deck draw AFTER the platform.
            for i = 1, dCount do
                local e = dPool[i]
                if not e.isPlatform and getEntryVerticalZ(e) >= deckZ then
                    local onDeck = e.vessel.x >= pLeft - PLATFORM_DECK_MARGIN_PX
                        and e.vessel.x <= pRight + PLATFORM_DECK_MARGIN_PX
                        and e.vessel.y >= pTop - PLATFORM_DECK_MARGIN_PX
                        and e.vessel.y <= pBottom + PLATFORM_DECK_MARGIN_PX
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

    -- 2. Pairwise dynamic overlap resolution with cliff-cover veto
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

---Sort `dynamicPool[1..dynamicCount]` (in-place insertion sort for typical frame counts, `table.sort` fallback when large).
---@return nil
function DepthSorter:sortDynamic()
    local count = self.dynamicCount
    if count <= 1 then
        return
    end

    local pool = self.dynamicPool
    if count <= INSERTION_SORT_MAX then
        for i = 2, count do
            local key = pool[i]
            local j = i - 1
            while j >= 1 and compareEntries(key, pool[j]) do
                pool[j + 1] = pool[j]
                j = j - 1
            end
            pool[j + 1] = key
        end
        return
    end

    local scratch = self.dynamicSortScratch
    for i = 1, count do
        scratch[i] = pool[i]
    end
    for i = count + 1, #scratch do
        scratch[i] = nil
    end
    table.sort(scratch, compareEntries)
    for i = 1, count do
        pool[i] = scratch[i]
    end
end

---O(S + D) linear two-pointer merge of sorted `staticPool` and sorted `dynamicPool` into `mergedPool`.
---@return RenderEntry[] mergedPool
---@return integer mergedCount
function DepthSorter:mergePools()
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
    return mPool, mi
end

---Return the merged entries from the most recent frame.
---@return RenderEntry[] entries
---@return integer count
function DepthSorter:getMergedEntries()
    return self.mergedPool, self.mergedCount
end

---Clear all static and dynamic sort state.
---@return nil
function DepthSorter:clear()
    self.compiled = nil
    self.clusterMax = {}
    self.supportAncestors = {}
    self.columnRunsByCol = {}
    self.columnRunRanges = {}
    self.staticPool = {}
    self.staticCount = 0
    self.dynamicCount = 0
    self.mergedCount = 0
    for i = 1, #self.mergedPool do
        self.mergedPool[i] = nil
    end
end

---Create a new `DepthSorter`.
---@return DepthSorter
function DepthSorter.new()
    local self = setmetatable({}, DepthSorter)
    self.compiled = nil
    self.clusterMax = {}
    self.supportAncestors = {}
    self.columnRunsByCol = {}
    self.columnRunRanges = {}
    self.staticPool = {}
    self.staticCount = 0
    self.dynamicPool = {}
    self.dynamicCount = 0
    self.dynamicSortScratch = {}
    self.mergedPool = {}
    self.mergedCount = 0
    return self
end

return DepthSorter
