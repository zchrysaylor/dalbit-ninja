---Build cap groups, caps, seams, cliff walls, flat layers and stickers from map geometry.
local grid = require("src.tilemap.grid")
local drawLayers = require("src.tilemap.drawLayers")
local mapGeometry = require("src.tilemap.mapGeometry")
local tileRules = require("src.tilemap.tileRules")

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

---@class mapTileBuilder
local mapTileBuilder = {}

local PRIORITY = drawLayers.PRIORITY

-- Pad ground fill beyond room bounds so cameras extended upward by north-edge cliffs show ground, not void.
local GROUND_BORDER_TILES = 3

local CARDINAL_OFFSETS = grid.cardinalOffsets

local inLookup = grid.contains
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

---Place a quarter of the source art in the same sorting group as its cap.
---@param outTiles CompiledTileRecord[]
---@param cap CompiledTileRecord
---@param set string
---@param id string
---@param x number
---@param y number
---@param backing boolean
---@return nil
local function addCorner(outTiles, cap, set, id, x, y, backing)
    local corner = Util.shallowCopy(cap)
    corner.x, corner.y = cap.x + cap.width * x, cap.y + cap.height * y
    corner.width, corner.height = cap.width / 2, cap.height / 2
    corner.tileset = set
    corner.layer = backing and "seam" or "topSeam"
    corner.typePriority = backing and PRIORITY.WALL_SEAM or PRIORITY.TOP_SEAM
    corner.tileId = id
    outTiles[#outTiles + 1] = corner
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

    for r = cluster.bounds.minR, cluster.bounds.maxR do
        local rowLookup = ownLookup[r]
        if rowLookup then
            for c = cluster.bounds.minC, cluster.bounds.maxC do
                if rowLookup[c] and not isCoveredAbove(mapData, c, r, cluster.apex) then
                    local southLip = hasSouthLip and inLookup(lipLookup, c, r + 1)
                    local run = cluster.columnRuns[r][c]
                    local tileId, cuts = tileRules.classifyCapTile(capLookup, capSet, c, r, southLip)
                    local cap = {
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
                    outTiles[#outTiles + 1] = cap

                    for _, cut in ipairs(cuts) do
                        addCorner(outTiles, cap, material.capTileset, cut.id, cut.x, cut.y, false)
                    end
                    for _, cut in ipairs(tileRules.stepBacking(mapData, capLookup, capSet, c, r, cluster.apex)) do
                        addCorner(outTiles, cap, cut.tileset, "wallInset", cut.x, cut.y, true)
                    end

                    if southLip then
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

---Fill rounded wall corners where the lower floor wraps around a cliff.
---Paint on that floor uses the same backing tile as its receiver.
local function addBacking(compiled, cluster, c, r, z)
    local surfaces = compiled.surfaceClusterIds
    local lowerId = grid.atHeight(surfaces, c, r + 1, z)
    if not lowerId or grid.atHeight(compiled.capBackingByCell, c, r, z) then
        return
    end
    if
        not (
            grid.atHeight(surfaces, c - 1, r, z)
            or grid.atHeight(surfaces, c, r, z)
            or grid.atHeight(surfaces, c + 1, r, z)
        )
    then
        return
    end

    local lower = compiled.clusters[lowerId]
    local material = TileAtlas.getMaterial(lower.blockType, lower.blockVariant)
    local set = TileAtlas.getTileset(material.capTileset)
    local elevation = Height.toPixels(z)
    local tile = {
        x = (c - 1) * compiled.tileWidth,
        y = (r - 1) * compiled.tileHeight - elevation,
        width = set.tileWidth,
        height = set.tileHeight,
        sortY = r * compiled.tileHeight,
        elevation = elevation,
        base = Height.toPixels(cluster.base),
        apex = z,
        layer = "capBacking",
        typePriority = PRIORITY.CAP_BACKING,
        tileId = "capX",
        tileset = material.capTileset,
        clusterId = cluster.id,
        receiverClusterId = lowerId,
        receiverCapGroupId = compiled.clusterCapGroup[lowerId],
        supportClusterIds = cluster.supportClusterIds,
        columnRun = cluster.columnRuns[r][c],
        isCapUnderlay = true,
    }
    local backing = compiled.capBackingByCell
    backing[r] = backing[r] or {}
    backing[r][c] = backing[r][c] or {}
    backing[r][c][z] = tile
    table.insert(compiled.elevatedTiles, tile)
end

---@param compiled CompiledMap
---@param cluster CompiledCluster
---@param material BlockMaterial
---@param wallEntries {col: integer, row: integer, isBottom: boolean, clipTop: integer, faceTopY: number, faceBottomY: number, record: CompiledTileRecord}[]
local function emitClusterWalls(compiled, cluster, material, wallEntries)
    local faces = compiled.southFacesByCluster[cluster.id]
    local tileW, tileH = compiled.tileWidth, compiled.tileHeight
    local outTiles = compiled.elevatedTiles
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
                    local wallRows, clipTop = tileRules.computeWallMetrics(face.dropPx, tileH, wallTuck)
                    local floorPx = Height.toPixels(face.floorZ)
                    local wallTopY = r * tileH - floorPx - wallRows * tileH
                    local run = cluster.columnRuns[r][c]

                    if face.floorZ > 0 then
                        addBacking(compiled, cluster, c, r, face.floorZ)
                    end

                    -- `findSouthFloor` only raises `floorZ` for grounded south stacks, so the wall
                    -- behind a step stays occluded down to `basePx` and can join side neighbors there.
                    local faceTopY = wallTopY + clipTop
                    local faceBottomY = r * tileH - math.min(basePx, floorPx)
                    for rowIdx = 0, wallRows - 1 do
                        local isBottom = (rowIdx == wallRows - 1)
                        local clip = rowIdx == 0 and clipTop or 0
                        local record = {
                            x = (c - 1) * tileW,
                            y = wallTopY + rowIdx * tileH + clip,
                            width = wallSet.tileWidth,
                            height = wallSet.tileHeight - clip,
                            sortY = r * tileH,
                            elevation = elevation,
                            base = basePx,
                            apex = cluster.apex,
                            layer = "side",
                            typePriority = PRIORITY.WALL,
                            -- joinWalls chooses the tile once neighboring spans are known.
                            tileset = material.wallTileset,
                            clusterId = cluster.id,
                            supportClusterIds = cluster.supportClusterIds,
                            columnRun = run,
                        }
                        outTiles[#outTiles + 1] = record
                        wallEntries[#wallEntries + 1] = {
                            col = c,
                            row = r,
                            isBottom = isBottom,
                            clipTop = clip,
                            faceTopY = faceTopY,
                            faceBottomY = faceBottomY,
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
---@param wallEntries {col: integer, row: integer, isBottom: boolean, clipTop: integer, faceTopY: number, faceBottomY: number, record: CompiledTileRecord}[]
---@param outTiles CompiledTileRecord[]
---@return nil
local function joinWalls(wallEntries, outTiles)
    ---@type table<integer, table<integer, {col: integer, row: integer, isBottom: boolean, clipTop: integer, faceTopY: number, faceBottomY: number, record: CompiledTileRecord}[]>>
    local byRowCol = {}
    for _, entry in ipairs(wallEntries) do
        local row = byRowCol[entry.row] or {}
        byRowCol[entry.row] = row
        row[entry.col] = row[entry.col] or {}
        table.insert(row[entry.col], entry)
    end

    local function addSeam(rec, neighbor, name, right)
        if not neighbor or neighbor.apex >= rec.apex then
            return
        end
        local quad = TileAtlas.getTileset(rec.tileset).quads[name]
        if not quad then
            return
        end
        local _, _, width, height = quad:getViewport()
        local seam = Util.shallowCopy(rec)
        seam.tileId = name
        seam.layer = "seam"
        seam.typePriority = PRIORITY.WALL_SEAM
        seam.width = width
        seam.height = height
        if right then
            seam.x = rec.x + rec.width - width
        end
        table.insert(outTiles, seam)
    end

    local function findOverlappingNeighbor(list, tileset, topY, bottomY)
        if not list then
            return nil
        end
        for i = 1, #list do
            local candidate = list[i]
            local other = candidate.record
            if other.tileset == tileset and candidate.faceTopY < bottomY and candidate.faceBottomY > topY then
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

        rec.tileId = tileRules.classifyWallTile(entry.isBottom, leftMatch ~= nil, rightMatch ~= nil, entry.clipTop)

        addSeam(rec, leftMatch, "wallSeamNW", false)
        addSeam(rec, rightMatch, "wallSeamNE", true)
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

    local function emit(layer, output)
        for _, entry in ipairs(mapData.layers[layer]) do
            local set = TileAtlas.getTileset(entry.tileset)
            output[#output + 1] = {
                x = (entry.col - 1) * tileW,
                y = (entry.row - 1) * tileH,
                width = set.tileWidth,
                height = set.tileHeight,
                sortY = entry.row * tileH,
                elevation = 0,
                base = 0,
                apex = 0,
                layer = layer,
                typePriority = PRIORITY.GROUND,
                tileId = entry.tile,
                tileset = entry.tileset,
            }
        end
    end
    emit("ground", flatGroundTiles)
    emit("overhead", overheadTiles)
end

---Compile authored stickers into flat and elevated tile records.
---@param mapData MapData
---@param compiled CompiledMap
---@param allowSticker? fun(spec: StickerSpec): boolean Optional predicate filtering conditional stickers.
---@return nil
function mapTileBuilder.buildStickers(mapData, compiled, allowSticker)
    local surfaceClusterIds = compiled.surfaceClusterIds
    local flatGroundStickers = {}
    local elevatedStickers = {}
    compiled.flatGroundStickers = flatGroundStickers
    compiled.elevatedStickers = elevatedStickers
    for i = 1, #mapData.stickers do
        local spec = mapData.stickers[i]
        if not allowSticker or allowSticker(spec) then
            local def = TileAtlas.getSticker(spec.sprite)
            local apex = spec.apex or 0
            local elevation = Height.toPixels(apex)
            local col, row = mapData:worldToCell(spec.x, spec.y)
            local clusterId = grid.atHeight(surfaceClusterIds, col, row, apex)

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
                supportClusterIds = clusterId and compiled.clusters[clusterId].supportClusterIds,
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
end

---Add base layers to the geometry. Terrain and stickers can be rebuilt separately.
---@param mapData MapData
---@param compiled CompiledMap
---@return nil
function mapTileBuilder.build(mapData, compiled)
    local groups, lookups = buildCapGroups(compiled.clusters)
    compiled.clusterCapGroup = groups
    compiled.capBackingByCell = {}
    compiled.flatGroundTiles = {}
    compiled.overheadTiles = {}
    compiled.elevatedTiles = {}
    emitFlatLayers(mapData, compiled.flatGroundTiles, compiled.overheadTiles)

    local walls = {}
    for _, cluster in ipairs(compiled.clusters) do
        local material = TileAtlas.getMaterial(cluster.blockType, cluster.blockVariant)
        local lookup = lookups[cluster.id]
        emitClusterCaps(mapData, cluster, groups[cluster.id], lookup, material, compiled.elevatedTiles)
        emitClusterWalls(compiled, cluster, material, walls)
    end
    joinWalls(walls, compiled.elevatedTiles)

    compiled.topOverhangPx = 0
    for _, tile in ipairs(compiled.elevatedTiles) do
        compiled.topOverhangPx = math.max(compiled.topOverhangPx, -tile.y)
    end
end

return mapTileBuilder
