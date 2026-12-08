---Visual tile pass for custom tilemaps.
---Takes `MapData` and pure `CompiledGeometry` and emits cap groups, stage-1/2 caps (with optional
---south lips, cap backing underlays, and seams), joined bottom-anchored walls, height-aware
---dual-grid terrain paint, flat layers, and sticker records using shared `tileRules` and `drawLayers`.

local drawLayers = require("src.realm.drawLayers")
local mapGeometry = require("src.realm.mapGeometry")
local tileRules = require("src.realm.tileRules")

---@class CompiledTileRecord
---@field x number Projected draw X in pixels.
---@field y number Projected draw Y in pixels.
---@field width integer Drawn tile width in pixels.
---@field height integer Drawn tile height in pixels.
---@field sortY number Ground-plane sort anchor Y.
---@field elevation number Surface elevation in pixels.
---@field base number Block bottom height in pixels.
---@field apex integer Surface height in `TILE_Z` steps.
---@field layer "ground"|"capBacking"|"side"|"seam"|"top"|"topSeam"|"floor"|"grit"|"turf"|"accent"|"overhead"|"sticker"
---@field typePriority number Tie-break priority within equal sort Y.
---@field tileId string Semantic tile name in `tileset`.
---@field tileset string Tileset ID in `TileAtlas`.
---@field clusterId? integer Owning cluster ID.
---@field capGroupId? integer Merged cap-group ID (shared by edge-adjacent same-apex same-cap clusters).
---@field receiverClusterId? integer Lower cluster ID receiving a `capBacking` underlay or underlay terrain paint.
---@field receiverCapGroupId? integer Cap-group ID of `receiverClusterId`.
---@field supportClusterIds? table<integer, boolean> Supporting lower clusters.
---@field columnRun? ColumnRun Shared north-south column run for cliff occlusion.
---@field lip? boolean True for synthetic overhanging south lips.
---@field isCapUnderlay? boolean True for `capBacking` and compressed underlay terrain tiles.
---@field isTerrainTile? boolean True for dual-grid terrain paint tiles.
---@field wallRowIndex? integer 0-based wall row index from top to bottom.

---@class CompiledTileOutput
---@field topOverhangPx number Pixels the tallest elevated tile projects above `y = 0` (>= 0).
---@field clusterCapGroup table<integer, integer> Map of `clusterId -> capGroupId`.
---@field capBackingByCell table<integer, table<integer, table<integer, CompiledTileRecord>>> `[row][col][apex] = capBacking` underlay record.
---@field flatGroundTiles CompiledTileRecord[]
---@field flatGroundTerrain CompiledTileRecord[]
---@field flatGroundStickers CompiledTileRecord[]
---@field elevatedTiles CompiledTileRecord[]
---@field elevatedTerrain CompiledTileRecord[]
---@field elevatedStickers CompiledTileRecord[]
---@field overheadTiles CompiledTileRecord[]

---@class mapTileBuilder
local mapTileBuilder = {}

local PRIORITY = drawLayers.PRIORITY

-- Pad ground fill beyond room bounds so cameras extended upward by north-edge cliffs show ground, not void.
local GROUND_BORDER_TILES = 3

local CARDINAL_OFFSETS = {
    { 0, -1 },
    { 1, 0 },
    { 0, 1 },
    { -1, 0 },
}

-- Hoisted constant seam descriptors (dx, dy, xFrac, yFrac) to avoid per-tile allocations.
local CAP_SEAM_CHECKS = {
    { "capSeamNW", -1, -1, 0, 0 },
    { "capSeamNE", 1, -1, 0.5, 0 },
    { "capSeamSW", -1, 1, 0, 0.5 },
    { "capSeamSE", 1, 1, 0.5, 0.5 },
}

-- Hoisted dual-grid vertex-to-cell corner stamps (colOffset, rowOffset, cornerBit).
local TERRAIN_VERTEX_STAMPS = {
    { -1, -1, 1 }, -- SE
    { 0, -1, 2 }, -- SW
    { 0, 0, 4 }, -- NW
    { -1, 0, 8 }, -- NE
}

local inLookup = tileRules.inLookup
local isCoveredAbove = mapGeometry.isCoveredAbove

---Group edge-adjacent clusters that share `(apex, capTileset)` via union-find so their caps
---autotile as one continuous surface while wall, base, and collision identities remain separate.
---@param clusters CompiledCluster[]
---@return table<integer, integer> clusterCapGroup
---@return table<integer, table<integer, table<integer, boolean>>> capGroupLookupByCluster
local function buildCapGroups(clusters)
    local parent = {}
    local cellOwners = {}

    local function find(x)
        while parent[x] ~= x do
            parent[x] = parent[parent[x]]
            x = parent[x]
        end
        return x
    end

    local function union(a, b)
        local ra, rb = find(a), find(b)
        if ra == rb then
            return
        end
        if ra < rb then
            parent[rb] = ra
        else
            parent[ra] = rb
        end
    end

    for i = 1, #clusters do
        local cluster = clusters[i]
        parent[cluster.id] = cluster.id
        local material = TileAtlas.getMaterial(cluster.blockType, cluster.blockVariant)
        local key = tostring(cluster.apex) .. ":" .. material.capTileset
        local ownerGrid = cellOwners[key]
        if not ownerGrid then
            ownerGrid = {}
            cellOwners[key] = ownerGrid
        end
        for ci = 1, #cluster.cells do
            local pair = cluster.cells[ci]
            local c, r = pair[1], pair[2]
            ownerGrid[r] = ownerGrid[r] or {}
            ownerGrid[r][c] = cluster.id
        end
    end

    for i = 1, #clusters do
        local cluster = clusters[i]
        local material = TileAtlas.getMaterial(cluster.blockType, cluster.blockVariant)
        local ownerGrid = cellOwners[tostring(cluster.apex) .. ":" .. material.capTileset]
        for ci = 1, #cluster.cells do
            local pair = cluster.cells[ci]
            local c, r = pair[1], pair[2]
            for oi = 1, 4 do
                local nc = c + CARDINAL_OFFSETS[oi][1]
                local nr = r + CARDINAL_OFFSETS[oi][2]
                local otherId = ownerGrid[nr] and ownerGrid[nr][nc]
                if otherId and otherId ~= cluster.id then
                    union(cluster.id, otherId)
                end
            end
        end
    end

    local rootLookups = {}
    local clusterCapGroup = {}
    for i = 1, #clusters do
        local cluster = clusters[i]
        local root = find(cluster.id)
        clusterCapGroup[cluster.id] = root
        local merged = rootLookups[root]
        if not merged then
            merged = {}
            rootLookups[root] = merged
        end
        for ci = 1, #cluster.cells do
            local pair = cluster.cells[ci]
            local c, r = pair[1], pair[2]
            merged[r] = merged[r] or {}
            merged[r][c] = true
        end
    end

    local capGroupLookupByCluster = {}
    for i = 1, #clusters do
        local cid = clusters[i].id
        capGroupLookupByCluster[cid] = rootLookups[clusterCapGroup[cid]]
    end

    return clusterCapGroup, capGroupLookupByCluster
end

---Emit stage-1/2 cap tiles (plus optional south lips and cap seams) for one cluster using its merged cap group.
---@param mapData MapData
---@param cluster CompiledCluster
---@param capGroupId integer
---@param capLookup table<integer, table<integer, boolean>>
---@param material BlockMaterial
---@param outTiles CompiledTileRecord[]
---@return nil
local function emitClusterCaps(mapData, cluster, capGroupId, capLookup, material, outTiles)
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local capSet = TileAtlas.getTileset(material.capTileset)
    local hasSouthLip = capSet.hasSouthLip
    local elevation = Height.toPixels(cluster.apex)
    local basePx = Height.toPixels(cluster.base)
    local ownLookup = cluster.lookup
    local lipLookup = {}

    if hasSouthLip then
        for r, rowMap in pairs(capLookup) do
            for c in pairs(rowMap) do
                if not isCoveredAbove(mapData, c, r, cluster.apex) and not inLookup(capLookup, c, r + 1) then
                    lipLookup[r + 1] = lipLookup[r + 1] or {}
                    lipLookup[r + 1][c] = true
                end
            end
        end
    end

    local hasCapSeam = capSet.quads.capSeamNW ~= nil
        or capSet.quads.capSeamNE ~= nil
        or capSet.quads.capSeamSW ~= nil
        or capSet.quads.capSeamSE ~= nil

    for r = cluster.bounds.minR, cluster.bounds.maxR do
        local rowLookup = ownLookup[r]
        if rowLookup then
            for c = cluster.bounds.minC, cluster.bounds.maxC do
                if rowLookup[c] and not isCoveredAbove(mapData, c, r, cluster.apex) then
                    local mask = 0
                    if inLookup(capLookup, c, r - 1) then
                        mask = mask + 1
                    end
                    if inLookup(capLookup, c + 1, r) then
                        mask = mask + 2
                    end
                    if inLookup(capLookup, c, r + 1) or (hasSouthLip and inLookup(lipLookup, c, r + 1)) then
                        mask = mask + 4
                    end
                    if inLookup(capLookup, c - 1, r) then
                        mask = mask + 8
                    end

                    local run = cluster.columnRuns[r][c]
                    local tileId = tileRules.classifyCapTile(capLookup, capSet, c, r, mask)
                    outTiles[#outTiles + 1] = {
                        x = (c - 1) * tileW,
                        y = (r - 1) * tileH - elevation,
                        width = capSet.tileWidth,
                        height = capSet.tileHeight,
                        sortY = r * tileH,
                        elevation = elevation,
                        base = basePx,
                        apex = cluster.apex,
                        layer = "top",
                        typePriority = PRIORITY.CAP,
                        tileId = tileId,
                        tileset = material.capTileset,
                        clusterId = cluster.id,
                        capGroupId = capGroupId,
                        supportClusterIds = cluster.supportClusterIds,
                        columnRun = run,
                    }

                    if hasCapSeam then
                        for si = 1, 4 do
                            local seam = CAP_SEAM_CHECKS[si]
                            local seamName = seam[1]
                            if capSet.quads[seamName]
                                and isCoveredAbove(mapData, c + seam[2], r + seam[3], cluster.apex)
                            then
                                local _, _, sw, sh = capSet.quads[seamName]:getViewport()
                                outTiles[#outTiles + 1] = {
                                    x = (c - 1) * tileW + tileW * seam[4],
                                    y = (r - 1) * tileH - elevation + tileH * seam[5],
                                    width = sw,
                                    height = sh,
                                    sortY = r * tileH,
                                    elevation = elevation,
                                    base = basePx,
                                    apex = cluster.apex,
                                    layer = "topSeam",
                                    typePriority = PRIORITY.TOP_SEAM,
                                    tileId = seamName,
                                    tileset = material.capTileset,
                                    clusterId = cluster.id,
                                    capGroupId = capGroupId,
                                    supportClusterIds = cluster.supportClusterIds,
                                    columnRun = run,
                                }
                            end
                        end
                    end

                    if hasSouthLip and inLookup(lipLookup, c, r + 1) then
                        local lipMask = 1 -- N is always connected to the cap cell above
                        if inLookup(lipLookup, c + 1, r + 1) or inLookup(capLookup, c + 1, r + 1) then
                            lipMask = lipMask + 2
                        end
                        if inLookup(lipLookup, c - 1, r + 1) or inLookup(capLookup, c - 1, r + 1) then
                            lipMask = lipMask + 8
                        end

                        outTiles[#outTiles + 1] = {
                            x = (c - 1) * tileW,
                            y = r * tileH - elevation,
                            width = capSet.tileWidth,
                            height = capSet.tileHeight,
                            sortY = r * tileH, -- lip keeps its cap's sort anchor
                            elevation = elevation,
                            base = basePx,
                            apex = cluster.apex,
                            layer = "top",
                            typePriority = PRIORITY.CAP,
                            tileId = tileRules.CAP_MASK_NAMES[lipMask],
                            tileset = material.capTileset,
                            clusterId = cluster.id,
                            capGroupId = capGroupId,
                            supportClusterIds = cluster.supportClusterIds,
                            columnRun = run,
                            lip = true,
                        }
                    end
                end
            end
        end
    end
end

---Emit bottom-anchored wall tiles and `capBacking` underlays for one cluster using precomputed south faces.
---@param mapData MapData
---@param cluster CompiledCluster
---@param faces table<integer, table<integer, SouthFaceCell>>
---@param capLookup table<integer, table<integer, boolean>>
---@param material BlockMaterial
---@param clusters CompiledCluster[]
---@param clusterCapGroup table<integer, integer>
---@param surfaceClusterIds table<integer, table<integer, table<integer, integer>>>
---@param outTiles CompiledTileRecord[]
---@param wallEntries {col: integer, row: integer, isBottom: boolean, record: CompiledTileRecord}[]
---@param capBackingByCell table<integer, table<integer, table<integer, CompiledTileRecord>>>
---@return nil
local function emitClusterWalls(
    mapData,
    cluster,
    faces,
    capLookup,
    material,
    clusters,
    clusterCapGroup,
    surfaceClusterIds,
    outTiles,
    wallEntries,
    capBackingByCell
)
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local wallSet = TileAtlas.getTileset(material.wallTileset)
    local capSet = TileAtlas.getTileset(material.capTileset)
    local wallTuck = capSet.wallTuck or 0
    local elevation = Height.toPixels(cluster.apex)
    local basePx = Height.toPixels(cluster.base)

    for r = cluster.bounds.minR, cluster.bounds.maxR do
        local rowFaces = faces[r]
        if rowFaces then
            for c = cluster.bounds.minC, cluster.bounds.maxC do
                local face = rowFaces[c]
                if face then
                    local hasLeft = rowFaces[c - 1] ~= nil
                    local hasRight = rowFaces[c + 1] ~= nil
                    local wallRows = tileRules.computeWallMetrics(
                        face.dropPx,
                        tileH,
                        inLookup(capLookup, c, r - 1),
                        wallTuck
                    )
                    local floorPx = Height.toPixels(face.floorZ)
                    local wallTopY = r * tileH - floorPx - wallRows * tileH
                    local run = cluster.columnRuns[r][c]

                    -- Emit deduplicated `capBacking` underlay where a lower plateau wraps around this cliff base
                    -- (L-wrap or stacked inset), plugging rounded wall corners and letting terrain paint extend under.
                    if face.floorZ > 0 then
                        local southRow = surfaceClusterIds[r + 1]
                        local lowerId = southRow and southRow[c] and southRow[c][face.floorZ]
                        if lowerId then
                            local lowerCluster = clusters[lowerId]
                            local sameRow = surfaceClusterIds[r]
                            local hasLowerWest = sameRow and sameRow[c - 1] and sameRow[c - 1][face.floorZ] ~= nil
                            local hasLowerEast = sameRow and sameRow[c + 1] and sameRow[c + 1][face.floorZ] ~= nil
                            local hasLowerUnder = sameRow and sameRow[c] and sameRow[c][face.floorZ] ~= nil
                            if lowerCluster and (hasLowerWest or hasLowerEast or hasLowerUnder) then
                                local lowerMat = TileAtlas.getMaterial(lowerCluster.blockType, lowerCluster.blockVariant)
                                local lowerCapSet = TileAtlas.getTileset(lowerMat.capTileset)
                                capBackingByCell[r] = capBackingByCell[r] or {}
                                capBackingByCell[r][c] = capBackingByCell[r][c] or {}
                                if not capBackingByCell[r][c][face.floorZ] then
                                    local backing = {
                                        x = (c - 1) * tileW,
                                        y = (r - 1) * tileH - floorPx,
                                        width = lowerCapSet.tileWidth,
                                        height = lowerCapSet.tileHeight,
                                        sortY = r * tileH,
                                        elevation = floorPx,
                                        base = basePx,
                                        apex = face.floorZ,
                                        layer = "capBacking",
                                        typePriority = PRIORITY.CAP_BACKING,
                                        tileId = "capX",
                                        tileset = lowerMat.capTileset,
                                        clusterId = cluster.id,
                                        receiverClusterId = lowerId,
                                        receiverCapGroupId = clusterCapGroup[lowerId],
                                        supportClusterIds = cluster.supportClusterIds,
                                        columnRun = run,
                                        isCapUnderlay = true,
                                    }
                                    capBackingByCell[r][c][face.floorZ] = backing
                                    outTiles[#outTiles + 1] = backing
                                end
                            end
                        end
                    end

                    for rowIdx = 0, wallRows - 1 do
                        local isBottom = (rowIdx == wallRows - 1)
                        local record = {
                            x = (c - 1) * tileW,
                            y = wallTopY + rowIdx * tileH,
                            width = wallSet.tileWidth,
                            height = wallSet.tileHeight,
                            sortY = r * tileH,
                            elevation = elevation,
                            base = basePx,
                            apex = cluster.apex,
                            layer = "side",
                            typePriority = PRIORITY.WALL,
                            tileId = tileRules.classifyWallTile(isBottom, hasLeft, hasRight),
                            tileset = material.wallTileset,
                            clusterId = cluster.id,
                            supportClusterIds = cluster.supportClusterIds,
                            columnRun = run,
                            wallRowIndex = rowIdx,
                        }
                        outTiles[#outTiles + 1] = record
                        wallEntries[#wallEntries + 1] = {
                            col = c,
                            row = r,
                            isBottom = isBottom,
                            record = record,
                        }
                    end
                end
            end
        end
    end
end

---Reclassify every emitted wall tile against `(col ± 1, row)` neighbors sharing the same wall tileset
---whose vertical pixel spans overlap, so adjacent cliffs of different heights merge cleanly on shared rows
---and keep crisp outer edges where one rises taller. Also emits optional `wallSeam*` overlays if present.
---@param wallEntries {col: integer, row: integer, isBottom: boolean, record: CompiledTileRecord}[]
---@param outTiles CompiledTileRecord[]
---@return nil
local function joinWalls(wallEntries, outTiles)
    ---@type table<integer, table<integer, {col: integer, row: integer, isBottom: boolean, record: CompiledTileRecord}[]>>
    local byRowCol = {}
    for i = 1, #wallEntries do
        local entry = wallEntries[i]
        local rowMap = byRowCol[entry.row]
        if not rowMap then
            rowMap = {}
            byRowCol[entry.row] = rowMap
        end
        local colList = rowMap[entry.col]
        if not colList then
            colList = {}
            rowMap[entry.col] = colList
        end
        colList[#colList + 1] = entry
    end

    local function findOverlappingNeighbor(list, tileset, topY, bottomY)
        if not list then
            return nil
        end
        for i = 1, #list do
            local other = list[i].record
            if other.tileset == tileset and other.y < bottomY and (other.y + other.height) > topY then
                return other
            end
        end
        return nil
    end

    for i = 1, #wallEntries do
        local entry = wallEntries[i]
        local rec = entry.record
        local rowMap = byRowCol[entry.row]
        local topY = rec.y
        local bottomY = rec.y + rec.height

        local leftMatch = findOverlappingNeighbor(rowMap[entry.col - 1], rec.tileset, topY, bottomY)
        local rightMatch = findOverlappingNeighbor(rowMap[entry.col + 1], rec.tileset, topY, bottomY)

        rec.tileId = tileRules.classifyWallTile(entry.isBottom, leftMatch ~= nil, rightMatch ~= nil)

        local wallSet = TileAtlas.getTileset(rec.tileset)
        if leftMatch and leftMatch.apex < rec.apex and wallSet.quads.wallSeamNW then
            local _, _, sw, sh = wallSet.quads.wallSeamNW:getViewport()
            outTiles[#outTiles + 1] = {
                x = rec.x,
                y = rec.y,
                width = sw,
                height = sh,
                sortY = rec.sortY,
                elevation = rec.elevation,
                base = rec.base,
                apex = rec.apex,
                layer = "seam",
                typePriority = PRIORITY.WALL_SEAM,
                tileId = "wallSeamNW",
                tileset = rec.tileset,
                clusterId = rec.clusterId,
                supportClusterIds = rec.supportClusterIds,
                columnRun = rec.columnRun,
            }
        end
        if rightMatch and rightMatch.apex < rec.apex and wallSet.quads.wallSeamNE then
            local _, _, sw, sh = wallSet.quads.wallSeamNE:getViewport()
            outTiles[#outTiles + 1] = {
                x = rec.x + rec.width - sw,
                y = rec.y,
                width = sw,
                height = sh,
                sortY = rec.sortY,
                elevation = rec.elevation,
                base = rec.base,
                apex = rec.apex,
                layer = "seam",
                typePriority = PRIORITY.WALL_SEAM,
                tileId = "wallSeamNE",
                tileset = rec.tileset,
                clusterId = rec.clusterId,
                supportClusterIds = rec.supportClusterIds,
                columnRun = rec.columnRun,
            }
        end
    end
end

---Resolve what kind of terrain receiver exists at `(col, row, z)`.
---Shared by the terrain compiler, editor preview, and editor commit so all three agree exactly.
---@param mapData MapData
---@param surfaceClusterIds table<integer, table<integer, table<integer, integer>>>
---@param capBackingByCell table<integer, table<integer, table<integer, CompiledTileRecord>>>
---@param col integer
---@param row integer
---@param z integer
---@return "ground"|"backing"|"cap"|nil kind
---@return CompiledTileRecord|integer|nil receiver Backing record (`"backing"`) or cluster ID (`"cap"`).
function mapTileBuilder.resolveTerrainReceiver(mapData, surfaceClusterIds, capBackingByCell, col, row, z)
    if not mapData:inBounds(col, row) then
        return nil, nil
    end
    if z == 0 then
        if mapData.groundBlock and mapData.groundBlock ~= "none" then
            return "ground", nil
        end
        return nil, nil
    end
    local backing = capBackingByCell
        and capBackingByCell[row]
        and capBackingByCell[row][col]
        and capBackingByCell[row][col][z]
    if backing then
        return "backing", backing
    end
    local rowMap = surfaceClusterIds and surfaceClusterIds[row]
    local colMap = rowMap and rowMap[col]
    local cid = colMap and colMap[z]
    if cid and not isCoveredAbove(mapData, col, row, z) then
        return "cap", cid
    end
    return nil, nil
end

---Compile vertex-authored dual-grid terrain paint into `flatGroundTerrain` (`z == 0`) and `elevatedTerrain` (`z > 0`).
---@param mapData MapData
---@param clusters CompiledCluster[]
---@param surfaceClusterIds table<integer, table<integer, table<integer, integer>>>
---@param capBackingByCell table<integer, table<integer, table<integer, CompiledTileRecord>>>
---@param flatGroundTerrain CompiledTileRecord[]
---@param elevatedTerrain CompiledTileRecord[]
---@return nil
local function emitTerrain(mapData, clusters, surfaceClusterIds, capBackingByCell, flatGroundTerrain, elevatedTerrain)
    if not mapData.terrain or next(mapData.terrain) == nil then
        return
    end

    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight

    local zLevels = {}
    for z in pairs(mapData.terrain) do
        zLevels[#zLevels + 1] = z
    end
    table.sort(zLevels)

    for zi = 1, #zLevels do
        local z = zLevels[zi]
        local byLayer = mapData.terrain[z]
        for li = 1, #MapData.TERRAIN_LAYERS do
            local paintLayer = MapData.TERRAIN_LAYERS[li]
            local byVy = byLayer and byLayer[paintLayer]
            if byVy then
                ---@type table<string, table<integer, table<integer, integer>>>
                local masksByType = {}
                local typeNames = {}

                for vy, byVx in pairs(byVy) do
                    for vx, terrainType in pairs(byVx) do
                        local byRow = masksByType[terrainType]
                        if not byRow then
                            byRow = {}
                            masksByType[terrainType] = byRow
                            typeNames[#typeNames + 1] = terrainType
                        end

                        for si = 1, 4 do
                            local stamp = TERRAIN_VERTEX_STAMPS[si]
                            local c = vx + stamp[1]
                            local r = vy + stamp[2]
                            if mapData:inBounds(c, r) then
                                local rowMasks = byRow[r]
                                if not rowMasks then
                                    rowMasks = {}
                                    byRow[r] = rowMasks
                                end
                                rowMasks[c] = (rowMasks[c] or 0) + stamp[3]
                            end
                        end
                    end
                end

                table.sort(typeNames)
                local layerPriority = PRIORITY.TERRAIN[paintLayer]
                local underlayPriority = PRIORITY.TERRAIN_UNDERLAY[paintLayer]

                for ti = 1, #typeNames do
                    local terrainType = typeNames[ti]
                    local tilesetId = TileAtlas.getTerrainTileset(terrainType)
                    local set = TileAtlas.getTileset(tilesetId)
                    local byRow = masksByType[terrainType]

                    local rows = {}
                    for r in pairs(byRow) do
                        rows[#rows + 1] = r
                    end
                    table.sort(rows)

                    for ri = 1, #rows do
                        local r = rows[ri]
                        local rowMasks = byRow[r]
                        local cols = {}
                        for c in pairs(rowMasks) do
                            cols[#cols + 1] = c
                        end
                        table.sort(cols)

                        for ci = 1, #cols do
                            local c = cols[ci]
                            local mask = rowMasks[c]
                            local tileIds = tileRules.classifyTerrainMask(mask, tilesetId)

                            if #tileIds > 0 then
                                local receiverKind, receiver = mapTileBuilder.resolveTerrainReceiver(
                                    mapData,
                                    surfaceClusterIds,
                                    capBackingByCell,
                                    c,
                                    r,
                                    z
                                )
                                if receiverKind == "ground" then
                                    for ki = 1, #tileIds do
                                        flatGroundTerrain[#flatGroundTerrain + 1] = {
                                            x = (c - 1) * tileW,
                                            y = (r - 1) * tileH,
                                            width = set.tileWidth,
                                            height = set.tileHeight,
                                            sortY = r * tileH,
                                            elevation = 0,
                                            base = 0,
                                            apex = 0,
                                            layer = paintLayer,
                                            typePriority = layerPriority,
                                            tileId = tileIds[ki],
                                            tileset = tilesetId,
                                            isTerrainTile = true,
                                        }
                                    end
                                elseif receiverKind == "backing" then
                                    local backing = receiver --[[@as CompiledTileRecord]]
                                    local elevation = Height.toPixels(z)
                                    for ki = 1, #tileIds do
                                        elevatedTerrain[#elevatedTerrain + 1] = {
                                            x = (c - 1) * tileW,
                                            y = (r - 1) * tileH - elevation,
                                            width = set.tileWidth,
                                            height = set.tileHeight,
                                            sortY = backing.sortY,
                                            elevation = elevation,
                                            base = backing.base,
                                            apex = z,
                                            layer = paintLayer,
                                            typePriority = underlayPriority,
                                            tileId = tileIds[ki],
                                            tileset = tilesetId,
                                            clusterId = backing.clusterId,
                                            receiverClusterId = backing.receiverClusterId,
                                            receiverCapGroupId = backing.receiverCapGroupId,
                                            supportClusterIds = backing.supportClusterIds,
                                            columnRun = backing.columnRun,
                                            isCapUnderlay = true,
                                            isTerrainTile = true,
                                        }
                                    end
                                elseif receiverKind == "cap" then
                                    local cid = receiver --[[@as integer]]
                                    local cluster = clusters[cid]
                                    local elevation = Height.toPixels(z)
                                    for ki = 1, #tileIds do
                                        elevatedTerrain[#elevatedTerrain + 1] = {
                                            x = (c - 1) * tileW,
                                            y = (r - 1) * tileH - elevation,
                                            width = set.tileWidth,
                                            height = set.tileHeight,
                                            sortY = r * tileH,
                                            elevation = elevation,
                                            base = Height.toPixels(cluster.base),
                                            apex = z,
                                            layer = paintLayer,
                                            typePriority = layerPriority,
                                            tileId = tileIds[ki],
                                            tileset = tilesetId,
                                            clusterId = cid,
                                            supportClusterIds = cluster.supportClusterIds,
                                            columnRun = cluster.columnRuns[r][c],
                                            isTerrainTile = true,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

---Emit height-0 base ground fill plus any flat `layers.ground` and `layers.overhead` entries.
---@param mapData MapData
---@param flatGroundTiles CompiledTileRecord[]
---@param overheadTiles CompiledTileRecord[]
---@return nil
local function emitFlatLayers(mapData, flatGroundTiles, overheadTiles)
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight

    if mapData.groundBlock and mapData.groundBlock ~= "none" then
        local material = TileAtlas.getMaterial(mapData.groundBlock, 1)
        local capSet = TileAtlas.getTileset(material.capTileset)
        for r = 1 - GROUND_BORDER_TILES, mapData.height + GROUND_BORDER_TILES do
            for c = 1 - GROUND_BORDER_TILES, mapData.width + GROUND_BORDER_TILES do
                flatGroundTiles[#flatGroundTiles + 1] = {
                    x = (c - 1) * tileW,
                    y = (r - 1) * tileH,
                    width = capSet.tileWidth,
                    height = capSet.tileHeight,
                    sortY = r * tileH,
                    elevation = 0,
                    base = 0,
                    apex = 0,
                    layer = "ground",
                    typePriority = PRIORITY.GROUND,
                    tileId = "capX",
                    tileset = material.capTileset,
                }
            end
        end
    end

    for i = 1, #mapData.layers.ground do
        local entry = mapData.layers.ground[i]
        local set = TileAtlas.getTileset(entry.tileset)
        flatGroundTiles[#flatGroundTiles + 1] = {
            x = (entry.col - 1) * tileW,
            y = (entry.row - 1) * tileH,
            width = set.tileWidth,
            height = set.tileHeight,
            sortY = entry.row * tileH,
            elevation = 0,
            base = 0,
            apex = 0,
            layer = "ground",
            typePriority = PRIORITY.GROUND,
            tileId = entry.tile,
            tileset = entry.tileset,
        }
    end

    for i = 1, #mapData.layers.overhead do
        local entry = mapData.layers.overhead[i]
        local set = TileAtlas.getTileset(entry.tileset)
        overheadTiles[#overheadTiles + 1] = {
            x = (entry.col - 1) * tileW,
            y = (entry.row - 1) * tileH,
            width = set.tileWidth,
            height = set.tileHeight,
            sortY = entry.row * tileH,
            elevation = 0,
            base = 0,
            apex = 0,
            layer = "overhead",
            typePriority = PRIORITY.GROUND,
            tileId = entry.tile,
            tileset = entry.tileset,
        }
    end
end

---Emit compiled sticker records split into ground (`apex == 0`) and elevated (`apex > 0`) pools.
---@param mapData MapData
---@param surfaceClusterIds table<integer, table<integer, table<integer, integer>>>
---@param flatGroundStickers CompiledTileRecord[]
---@param elevatedStickers CompiledTileRecord[]
---@return nil
local function emitStickers(mapData, surfaceClusterIds, flatGroundStickers, elevatedStickers)
    for i = 1, #mapData.stickers do
        local spec = mapData.stickers[i]
        local def = TileAtlas.getSticker(spec.sprite)
        local apex = spec.apex or 0
        local elevation = Height.toPixels(apex)
        local col, row = mapData:worldToCell(spec.x, spec.y)
        local rowMap = surfaceClusterIds[row]
        local colMap = rowMap and rowMap[col]
        local clusterId = (apex > 0 and colMap) and colMap[apex] or nil

        local record = {
            x = math.floor(spec.x - def.width / 2),
            y = math.floor(spec.y - elevation - def.height / 2),
            width = def.width,
            height = def.height,
            sortY = spec.y,
            elevation = elevation,
            base = elevation,
            apex = apex,
            layer = "sticker",
            typePriority = PRIORITY.STICKER,
            tileId = def.id,
            tileset = def.tileset,
            clusterId = clusterId,
        }

        if apex == 0 then
            flatGroundStickers[#flatGroundStickers + 1] = record
        else
            elevatedStickers[#elevatedStickers + 1] = record
        end
    end
end

---Compile all visual tile records from `mapData` and `geometry` using `TileAtlas`.
---@param mapData MapData
---@param geometry CompiledGeometry
---@return CompiledTileOutput
function mapTileBuilder.build(mapData, geometry)
    local clusters = geometry.clusters
    local surfaceClusterIds = geometry.surfaceClusterIds
    local southFacesByCluster = geometry.southFacesByCluster
    local clusterCapGroup, capGroupLookupByCluster = buildCapGroups(clusters)

    local flatGroundTiles = {}
    local flatGroundTerrain = {}
    local flatGroundStickers = {}
    local elevatedTiles = {}
    local elevatedTerrain = {}
    local elevatedStickers = {}
    local overheadTiles = {}

    local wallEntries = {}
    local capBackingByCell = {}

    emitFlatLayers(mapData, flatGroundTiles, overheadTiles)

    for i = 1, #clusters do
        local cluster = clusters[i]
        local material = TileAtlas.getMaterial(cluster.blockType, cluster.blockVariant)
        local capGroupId = clusterCapGroup[cluster.id]
        local capLookup = capGroupLookupByCluster[cluster.id]
        emitClusterCaps(mapData, cluster, capGroupId, capLookup, material, elevatedTiles)
        emitClusterWalls(
            mapData,
            cluster,
            southFacesByCluster[cluster.id],
            capLookup,
            material,
            clusters,
            clusterCapGroup,
            surfaceClusterIds,
            elevatedTiles,
            wallEntries,
            capBackingByCell
        )
    end

    joinWalls(wallEntries, elevatedTiles)
    emitTerrain(mapData, clusters, surfaceClusterIds, capBackingByCell, flatGroundTerrain, elevatedTerrain)
    emitStickers(mapData, surfaceClusterIds, flatGroundStickers, elevatedStickers)

    local minProjectedY = 0
    for i = 1, #elevatedTiles do
        if elevatedTiles[i].y < minProjectedY then
            minProjectedY = elevatedTiles[i].y
        end
    end
    local topOverhangPx = math.max(0, -minProjectedY)

    return {
        topOverhangPx = topOverhangPx,
        clusterCapGroup = clusterCapGroup,
        capBackingByCell = capBackingByCell,
        flatGroundTiles = flatGroundTiles,
        flatGroundTerrain = flatGroundTerrain,
        flatGroundStickers = flatGroundStickers,
        elevatedTiles = elevatedTiles,
        elevatedTerrain = elevatedTerrain,
        elevatedStickers = elevatedStickers,
        overheadTiles = overheadTiles,
    }
end

return mapTileBuilder
