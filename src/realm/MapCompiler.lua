---Pure deterministic geometry compiler for custom tilemaps.
---Derives clusters, ground-plane block colliders, stage-1 caps (with optional south lips),
---bottom-anchored walls, column runs, flat layers, and sticker records from `MapData`.

---@class CompiledCluster
---@field id integer Local 1-based cluster ID (rebuilt on every compile; never saved).
---@field base integer Bottom height in `TILE_Z` steps.
---@field apex integer Top height in `TILE_Z` steps.
---@field blockType string Material ID.
---@field blockVariant integer Material variant.
---@field cells integer[][] Array of `{ col, row }` pairs.
---@field lookup table<integer, table<integer, boolean>> `[row][col] = true`.
---@field bounds {minC: integer, maxC: integer, minR: integer, maxR: integer}
---@field supportClusterIds table<integer, boolean> Lower cluster IDs whose top touches this cluster's base.
---@field columnRuns table<integer, table<integer, ColumnRun>> `[row][col] = ColumnRun`.

---@class ColumnRun
---@field clusterId integer Owning cluster ID.
---@field col integer 1-based column.
---@field minRow integer Northmost row in the contiguous strip.
---@field maxRow integer Southmost row in the contiguous strip.
---@field left number Ground-plane left X in pixels.
---@field right number Ground-plane right X in pixels.
---@field top number Ground-plane top Y in pixels.
---@field bottom number Ground-plane bottom Y in pixels.
---@field elevation number Surface elevation in pixels (`apex * TILE_Z`).
---@field base number Bottom height in pixels (`base * TILE_Z`).
---@field firstEffectiveSortY? number Populated by `TileRenderer` after static sort.
---@field lastEffectiveSortY? number Populated by `TileRenderer` after static sort.
---@field firstDepthSortY? number Populated by `TileRenderer` after static sort.
---@field lastDepthSortY? number Populated by `TileRenderer` after static sort.

---@class BlockColliderRect
---@field x number Ground-plane top-left X in pixels.
---@field y number Ground-plane top-left Y in pixels.
---@field width number Ground-plane width in pixels.
---@field height number Ground-plane height in pixels.
---@field base number Bottom height in pixels (`bottom * TILE_Z`).
---@field top number Top height in pixels (`top * TILE_Z`).
---@field clusterId integer Owning cluster ID.

---@class CompiledTileRecord
---@field x number Projected draw X in pixels.
---@field y number Projected draw Y in pixels.
---@field width integer Drawn tile width in pixels.
---@field height integer Drawn tile height in pixels.
---@field sortY number Ground-plane sort anchor Y.
---@field elevation number Surface elevation in pixels.
---@field base number Block bottom height in pixels.
---@field apex integer Surface height in `TILE_Z` steps.
---@field layer "ground"|"side"|"top"|"overhead"|"sticker"
---@field typePriority number Tie-break priority within equal sort Y.
---@field tileId string Semantic tile name in `tileset`.
---@field tileset string Tileset ID in `TileAtlas`.
---@field clusterId? integer Owning cluster ID.
---@field supportClusterIds? table<integer, boolean> Supporting lower clusters.
---@field columnRun? ColumnRun Shared north-south column run for cliff occlusion.
---@field lip? boolean True for synthetic overhanging south lips.
---@field wallRowIndex? integer 0-based wall row index from top to bottom.

---@class CompiledMap
---@field width integer
---@field height integer
---@field tileWidth integer
---@field tileHeight integer
---@field maxApex integer
---@field topOverhangPx number Pixels the tallest elevated tile projects above `y = 0` (>= 0).
---@field clusters CompiledCluster[]
---@field surfaceClusterIds table<integer, table<integer, table<integer, integer>>>
---@field colliders BlockColliderRect[]
---@field columnRuns ColumnRun[]
---@field flatGroundTiles CompiledTileRecord[]
---@field flatGroundStickers CompiledTileRecord[]
---@field elevatedTiles CompiledTileRecord[]
---@field elevatedStickers CompiledTileRecord[]
---@field overheadTiles CompiledTileRecord[]

---@class mapCompiler
local mapCompiler = {}

local PRIORITY_WALL = 0.01
local PRIORITY_CAP = 0.10
local PRIORITY_STICKER = 0.15
-- Pad ground fill beyond room bounds so cameras extended upward by north-edge cliffs show ground, not void.
local GROUND_BORDER_TILES = 3

-- 4-bit cardinal mask (N=1, E=2, S=4, W=8) -> stage-1 cap tile name
local CAP_MASK_NAMES = {
    [0] = "capSolo",
    [1] = "capVS",
    [2] = "capHW",
    [3] = "capSW",
    [4] = "capVN",
    [5] = "capVX",
    [6] = "capNW",
    [7] = "capW",
    [8] = "capHE",
    [9] = "capSE",
    [10] = "capHX",
    [11] = "capS",
    [12] = "capNE",
    [13] = "capE",
    [14] = "capN",
    [15] = "capX",
}

local CARDINAL_OFFSETS = {
    { 0, -1 },
    { 1, 0 },
    { 0, 1 },
    { -1, 0 },
}

---Find a layer in `(col, row)` matching `(bottom, top, type, variant)`.
---@param mapData MapData
---@param col integer
---@param row integer
---@param seed BlockLayer
---@return BlockLayer?
local function findMatchingLayer(mapData, col, row, seed)
    local cell = mapData:getCell(col, row)
    if not cell then
        return nil
    end

    local layers = cell.layers
    for i = 1, #layers do
        local layer = layers[i]
        if layer.bottom == seed.bottom
            and layer.top == seed.top
            and layer.type == seed.type
            and layer.variant == seed.variant
        then
            return layer
        end
    end
    return nil
end

---Flood-fill 4-connected layers sharing `(bottom, top, type, variant)` into clusters,
---building `surfaceClusterIds` and `supportClusterIds`.
---@param mapData MapData
---@return CompiledCluster[] clusters
---@return table<integer, table<integer, table<integer, integer>>> surfaceClusterIds
local function buildClusters(mapData)
    local clusters = {}
    local surfaceClusterIds = {}
    local visited = {}
    local nextClusterId = 0

    for r = 1, mapData.height do
        local row = mapData.matrix[r]
        for c = 1, mapData.width do
            local layers = row[c].layers
            for li = 1, #layers do
                local seed = layers[li]
                if not visited[seed] then
                    nextClusterId = nextClusterId + 1
                    local cluster = {
                        id = nextClusterId,
                        base = seed.bottom,
                        apex = seed.top,
                        blockType = seed.type,
                        blockVariant = seed.variant,
                        cells = {},
                        lookup = {},
                        bounds = { minC = c, maxC = c, minR = r, maxR = r },
                        supportClusterIds = {},
                        columnRuns = {},
                    }

                    visited[seed] = true
                    local queue = { { c, r } }
                    local head = 1

                    while head <= #queue do
                        local pair = queue[head]
                        head = head + 1
                        local cc, cr = pair[1], pair[2]

                        cluster.cells[#cluster.cells + 1] = pair
                        cluster.lookup[cr] = cluster.lookup[cr] or {}
                        cluster.lookup[cr][cc] = true

                        surfaceClusterIds[cr] = surfaceClusterIds[cr] or {}
                        surfaceClusterIds[cr][cc] = surfaceClusterIds[cr][cc] or {}
                        surfaceClusterIds[cr][cc][cluster.apex] = cluster.id

                        if cc < cluster.bounds.minC then
                            cluster.bounds.minC = cc
                        end
                        if cc > cluster.bounds.maxC then
                            cluster.bounds.maxC = cc
                        end
                        if cr < cluster.bounds.minR then
                            cluster.bounds.minR = cr
                        end
                        if cr > cluster.bounds.maxR then
                            cluster.bounds.maxR = cr
                        end

                        for oi = 1, 4 do
                            local nc = cc + CARDINAL_OFFSETS[oi][1]
                            local nr = cr + CARDINAL_OFFSETS[oi][2]
                            local match = findMatchingLayer(mapData, nc, nr, seed)
                            if match and not visited[match] then
                                visited[match] = true
                                queue[#queue + 1] = { nc, nr }
                            end
                        end
                    end

                    clusters[cluster.id] = cluster
                end
            end
        end
    end

    -- Link each elevated-base cluster to any lower cluster whose top touches its base.
    for i = 1, #clusters do
        local cluster = clusters[i]
        if cluster.base > 0 then
            for ci = 1, #cluster.cells do
                local pair = cluster.cells[ci]
                local cc, cr = pair[1], pair[2]
                local rowMap = surfaceClusterIds[cr]
                local colMap = rowMap and rowMap[cc]
                local lowerId = colMap and colMap[cluster.base]
                if lowerId and lowerId ~= cluster.id then
                    cluster.supportClusterIds[lowerId] = true
                end
            end
        end
    end

    return clusters, surfaceClusterIds
end

---Pack each cluster's footprint into ground-plane block collider rectangles.
---@param mapData MapData
---@param clusters CompiledCluster[]
---@return BlockColliderRect[]
local function buildColliders(mapData, clusters)
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local colliders = {}

    for i = 1, #clusters do
        local cluster = clusters[i]
        local rects = MapData.packRectangles(cluster.lookup)
        local basePx = cluster.base * TILE_Z
        local topPx = cluster.apex * TILE_Z

        for ri = 1, #rects do
            local rect = rects[ri]
            colliders[#colliders + 1] = {
                x = (rect.x - 1) * tileW,
                y = (rect.y - 1) * tileH,
                width = rect.xSpan * tileW,
                height = rect.ySpan * tileH,
                base = basePx,
                top = topPx,
                clusterId = cluster.id,
            }
        end
    end

    return colliders
end

---Build contiguous north-to-south column runs for every cluster (shared by reference across tiles).
---@param mapData MapData
---@param clusters CompiledCluster[]
---@return ColumnRun[]
local function buildColumnRuns(mapData, clusters)
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local allRuns = {}

    for i = 1, #clusters do
        local cluster = clusters[i]
        local b = cluster.bounds
        local elevation = cluster.apex * TILE_Z
        local basePx = cluster.base * TILE_Z

        for c = b.minC, b.maxC do
            local r = b.minR
            while r <= b.maxR do
                if cluster.lookup[r] and cluster.lookup[r][c] then
                    local rStart = r
                    while r + 1 <= b.maxR and cluster.lookup[r + 1] and cluster.lookup[r + 1][c] do
                        r = r + 1
                    end
                    local rEnd = r

                    local run = {
                        clusterId = cluster.id,
                        col = c,
                        minRow = rStart,
                        maxRow = rEnd,
                        left = (c - 1) * tileW,
                        right = c * tileW,
                        top = (rStart - 1) * tileH,
                        bottom = rEnd * tileH,
                        elevation = elevation,
                        base = basePx,
                        firstEffectiveSortY = nil,
                        lastEffectiveSortY = nil,
                    }
                    allRuns[#allRuns + 1] = run

                    for rr = rStart, rEnd do
                        cluster.columnRuns[rr] = cluster.columnRuns[rr] or {}
                        cluster.columnRuns[rr][c] = run
                    end
                end
                r = r + 1
            end
        end
    end

    return allRuns
end

---Return true if cell `(col, row)` has a layer spanning above `apex` (`bottom <= apex and top > apex`).
---@param mapData MapData
---@param col integer
---@param row integer
---@param apex integer
---@return boolean
local function isCoveredAbove(mapData, col, row, apex)
    local cell = mapData:getCell(col, row)
    if not cell then
        return false
    end
    local layers = cell.layers
    for i = 1, #layers do
        local layer = layers[i]
        if layer.bottom <= apex and layer.top > apex then
            return true
        end
    end
    return false
end

---Return true if cell `(col, row)` has a layer sitting flush on top of `apex` (`bottom == apex`)
---that also ends on row `row` (so its south wall will walk `stackBase` down through this layer).
---If the flush layer above overhangs south into `row + 1`, return false so this lower face still emits its wall.
---@param mapData MapData
---@param col integer
---@param row integer
---@param apex integer
---@return boolean
local function hasFlushWallAbove(mapData, col, row, apex)
    local cell = mapData:getCell(col, row)
    if not cell then
        return false
    end
    local layers = cell.layers
    for i = 1, #layers do
        local above = layers[i]
        if above.bottom == apex then
            return findMatchingLayer(mapData, col, row + 1, above) == nil
        end
    end
    return false
end

---Walk contiguous flush layers downward from `base` in cell `(col, row)` to find the continuous wall base.
---@param mapData MapData
---@param col integer
---@param row integer
---@param base integer
---@return integer stackBase
local function findStackBase(mapData, col, row, base)
    local cell = mapData:getCell(col, row)
    if not cell or base == 0 then
        return base
    end

    local current = base
    local changed = true
    while changed and current > 0 do
        changed = false
        local layers = cell.layers
        for i = 1, #layers do
            local layer = layers[i]
            if layer.top == current then
                current = layer.bottom
                changed = true
                break
            end
        end
    end
    return current
end

---Find the highest contiguous surface in south neighbor `(col, row + 1)` at or below `apex`
---whose stack extends down to or below `stackBase` (so floating south blocks don't truncate walls behind them).
---@param mapData MapData
---@param col integer
---@param row integer
---@param apex integer
---@param stackBase integer
---@return integer southFloor
local function findSouthFloor(mapData, col, row, apex, stackBase)
    local cell = mapData:getCell(col, row + 1)
    if not cell then
        return 0
    end

    local best = 0
    local layers = cell.layers
    for i = 1, #layers do
        local layer = layers[i]
        if layer.top <= apex and layer.top > best then
            local southStackBase = findStackBase(mapData, col, row + 1, layer.bottom)
            if southStackBase <= stackBase then
                best = layer.top
            end
        end
    end
    return best
end

---Return true if `(col, row)` is in `lookup`.
---@param lookup table<integer, table<integer, boolean>>
---@param col integer
---@param row integer
---@return boolean
local function inLookup(lookup, col, row)
    return lookup[row] ~= nil and lookup[row][col] == true
end

---Emit stage-1 cap tiles (and synthetic south lips for tilesets with `hasSouthLip = true`) for one cluster.
---@param mapData MapData
---@param cluster CompiledCluster
---@param material BlockMaterial
---@param outTiles CompiledTileRecord[]
---@return nil
local function emitClusterCaps(mapData, cluster, material, outTiles)
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local capSet = TileAtlas.getTileset(material.capTileset)
    local hasSouthLip = capSet.hasSouthLip
    local elevation = cluster.apex * TILE_Z
    local basePx = cluster.base * TILE_Z
    local lookup = cluster.lookup
    local lipLookup = {}

    if hasSouthLip then
        for i = 1, #cluster.cells do
            local pair = cluster.cells[i]
            local c, r = pair[1], pair[2]
            if not isCoveredAbove(mapData, c, r, cluster.apex) and not inLookup(lookup, c, r + 1) then
                lipLookup[r + 1] = lipLookup[r + 1] or {}
                lipLookup[r + 1][c] = true
            end
        end
    end

    for r = cluster.bounds.minR, cluster.bounds.maxR do
        local rowLookup = lookup[r]
        if rowLookup then
            for c = cluster.bounds.minC, cluster.bounds.maxC do
                if rowLookup[c] and not isCoveredAbove(mapData, c, r, cluster.apex) then
                    local mask = 0
                    if inLookup(lookup, c, r - 1) then
                        mask = mask + 1
                    end
                    if inLookup(lookup, c + 1, r) then
                        mask = mask + 2
                    end
                    if inLookup(lookup, c, r + 1) or (hasSouthLip and inLookup(lipLookup, c, r + 1)) then
                        mask = mask + 4
                    end
                    if inLookup(lookup, c - 1, r) then
                        mask = mask + 8
                    end

                    local run = cluster.columnRuns[r][c]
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
                        typePriority = PRIORITY_CAP,
                        tileId = CAP_MASK_NAMES[mask],
                        tileset = material.capTileset,
                        clusterId = cluster.id,
                        supportClusterIds = cluster.supportClusterIds,
                        columnRun = run,
                    }

                    if hasSouthLip and inLookup(lipLookup, c, r + 1) then
                        local lipMask = 1 -- N is always connected to the cap cell above
                        if inLookup(lipLookup, c + 1, r + 1) or inLookup(lookup, c + 1, r + 1) then
                            lipMask = lipMask + 2
                        end
                        if inLookup(lipLookup, c - 1, r + 1) or inLookup(lookup, c - 1, r + 1) then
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
                            typePriority = PRIORITY_CAP,
                            tileId = CAP_MASK_NAMES[lipMask],
                            tileset = material.capTileset,
                            clusterId = cluster.id,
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

---Choose the semantic wall tile name for a body or bottom row based on left/right face neighbors.
---@param isBottom boolean
---@param hasLeft boolean
---@param hasRight boolean
---@return string
local function classifyWallTile(isBottom, hasLeft, hasRight)
    if isBottom then
        if hasLeft and hasRight then
            return "wallBX"
        elseif hasRight then
            return "wallBW"
        elseif hasLeft then
            return "wallBE"
        end
        return "wallVB"
    end

    if hasLeft and hasRight then
        return "wallX"
    elseif hasRight then
        return "wallW"
    elseif hasLeft then
        return "wallE"
    end
    return "wallV"
end

---Emit bottom-anchored wall tiles for every exposed south face of one cluster.
---@param mapData MapData
---@param cluster CompiledCluster
---@param material BlockMaterial
---@param outTiles CompiledTileRecord[]
---@return nil
local function emitClusterWalls(mapData, cluster, material, outTiles)
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local wallSet = TileAtlas.getTileset(material.wallTileset)
    local capSet = TileAtlas.getTileset(material.capTileset)
    local wallTuck = capSet.wallTuck or 0
    local elevation = cluster.apex * TILE_Z
    local basePx = cluster.base * TILE_Z
    local lookup = cluster.lookup

    ---@type table<integer, table<integer, {floorZ: integer, dropPx: integer}>>
    local faces = {}
    for r = cluster.bounds.minR, cluster.bounds.maxR do
        local rowLookup = lookup[r]
        if rowLookup then
            for c = cluster.bounds.minC, cluster.bounds.maxC do
                if rowLookup[c]
                    and not inLookup(lookup, c, r + 1)
                    and not hasFlushWallAbove(mapData, c, r, cluster.apex)
                then
                    local stackBase = findStackBase(mapData, c, r, cluster.base)
                    local southFloor = findSouthFloor(mapData, c, r, cluster.apex, stackBase)
                    local floorZ = math.max(southFloor, stackBase)
                    local dropPx = math.max(0, (cluster.apex - floorZ) * TILE_Z)
                    if dropPx > 0 then
                        faces[r] = faces[r] or {}
                        faces[r][c] = { floorZ = floorZ, dropPx = dropPx }
                    end
                end
            end
        end
    end

    for r = cluster.bounds.minR, cluster.bounds.maxR do
        local rowFaces = faces[r]
        if rowFaces then
            for c = cluster.bounds.minC, cluster.bounds.maxC do
                local face = rowFaces[c]
                if face then
                    local hasLeft = rowFaces[c - 1] ~= nil
                    local hasRight = rowFaces[c + 1] ~= nil
                    -- Only apply wallTuck when the cap cell has a north neighbor (square top corners, south-edge tile).
                    local tuck = inLookup(lookup, c, r - 1) and wallTuck or 0
                    local wallRows = math.ceil((face.dropPx + tuck) / tileH)
                    local wallTopY = r * tileH - face.floorZ * TILE_Z - wallRows * tileH
                    local run = cluster.columnRuns[r][c]

                    for rowIdx = 0, wallRows - 1 do
                        local isBottom = (rowIdx == wallRows - 1)
                        outTiles[#outTiles + 1] = {
                            x = (c - 1) * tileW,
                            y = wallTopY + rowIdx * tileH,
                            width = wallSet.tileWidth,
                            height = wallSet.tileHeight,
                            sortY = r * tileH,
                            elevation = elevation,
                            base = basePx,
                            apex = cluster.apex,
                            layer = "side",
                            typePriority = PRIORITY_WALL,
                            tileId = classifyWallTile(isBottom, hasLeft, hasRight),
                            tileset = material.wallTileset,
                            clusterId = cluster.id,
                            supportClusterIds = cluster.supportClusterIds,
                            columnRun = run,
                            wallRowIndex = rowIdx,
                        }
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
                    typePriority = 0,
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
            typePriority = 0,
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
            typePriority = 0,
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
        local elevation = apex * TILE_Z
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
            typePriority = PRIORITY_STICKER,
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

---Compile `mapData` into clusters, ground-plane block colliders, tile records, and column runs.
---@param mapData MapData
---@return CompiledMap
function mapCompiler.compile(mapData)
    local clusters, surfaceClusterIds = buildClusters(mapData)
    local colliders = buildColliders(mapData, clusters)
    local columnRuns = buildColumnRuns(mapData, clusters)

    local flatGroundTiles = {}
    local flatGroundStickers = {}
    local elevatedTiles = {}
    local elevatedStickers = {}
    local overheadTiles = {}

    emitFlatLayers(mapData, flatGroundTiles, overheadTiles)

    for i = 1, #clusters do
        local cluster = clusters[i]
        local material = TileAtlas.getMaterial(cluster.blockType, cluster.blockVariant)
        emitClusterCaps(mapData, cluster, material, elevatedTiles)
        emitClusterWalls(mapData, cluster, material, elevatedTiles)
    end

    emitStickers(mapData, surfaceClusterIds, flatGroundStickers, elevatedStickers)

    local minProjectedY = 0
    for i = 1, #elevatedTiles do
        if elevatedTiles[i].y < minProjectedY then
            minProjectedY = elevatedTiles[i].y
        end
    end
    local topOverhangPx = math.max(0, -minProjectedY)

    return {
        width = mapData.width,
        height = mapData.height,
        tileWidth = mapData.tileWidth,
        tileHeight = mapData.tileHeight,
        maxApex = mapData.maxApex,
        topOverhangPx = topOverhangPx,
        clusters = clusters,
        surfaceClusterIds = surfaceClusterIds,
        colliders = colliders,
        columnRuns = columnRuns,
        flatGroundTiles = flatGroundTiles,
        flatGroundStickers = flatGroundStickers,
        elevatedTiles = elevatedTiles,
        elevatedStickers = elevatedStickers,
        overheadTiles = overheadTiles,
    }
end

return mapCompiler
