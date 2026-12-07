---Pure deterministic geometry compiler for custom tilemaps.
---Derives clusters, cap groups, ground-plane block colliders, stage-1/2 caps (with optional south lips,
---cap backing underlays, and seams), joined bottom-anchored walls, wall-face index, column runs,
---height-aware dual-grid terrain paint, flat layers, and sticker records from `MapData`.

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

---@class WallFaceRecord
---@field row integer 1-based south-face row.
---@field apex integer Surface height in `TILE_Z` steps.
---@field floorZ integer Height where the wall meets the surface below (`TILE_Z` steps).
---@field top number Visual top Y of the exposed cliff face in world pixels.
---@field bottom number Visual bottom Y of the exposed cliff face in world pixels.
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

---@class CompiledMap
---@field width integer
---@field height integer
---@field tileWidth integer
---@field tileHeight integer
---@field maxApex integer
---@field topOverhangPx number Pixels the tallest elevated tile projects above `y = 0` (>= 0).
---@field clusters CompiledCluster[]
---@field clusterCapGroup table<integer, integer> Map of `clusterId -> capGroupId`.
---@field surfaceClusterIds table<integer, table<integer, table<integer, integer>>>
---@field capBackingByCell table<integer, table<integer, table<integer, CompiledTileRecord>>> `[row][col][apex] = capBacking` underlay record.
---@field wallFaces table<integer, WallFaceRecord[]> Exposed cliff faces indexed by 1-based column.
---@field colliders BlockColliderRect[]
---@field columnRuns ColumnRun[]
---@field flatGroundTiles CompiledTileRecord[]
---@field flatGroundTerrain CompiledTileRecord[]
---@field flatGroundStickers CompiledTileRecord[]
---@field elevatedTiles CompiledTileRecord[]
---@field elevatedTerrain CompiledTileRecord[]
---@field elevatedStickers CompiledTileRecord[]
---@field overheadTiles CompiledTileRecord[]

---@class mapCompiler
local mapCompiler = {}

local PRIORITY_CAP_BACKING = 0.005
local PRIORITY_WALL = 0.01
local PRIORITY_WALL_SEAM = 0.05
local PRIORITY_CAP = 0.10
local PRIORITY_TOP_SEAM = 0.105
local PRIORITY_STICKER = 0.15

local TERRAIN_LAYER_PRIORITY = {
    floor = 0.11,
    grit = 0.12,
    turf = 0.13,
    accent = 0.14,
}

local TERRAIN_UNDERLAY_FRAC = {
    floor = 0.15,
    grit = 0.35,
    turf = 0.55,
    accent = 0.75,
}

-- Dual-grid 4-bit corner mask (SE=1, SW=2, NW=4, NE=8) -> semantic ground tile name
local TERRAIN_MASK_NAMES = {
    [1] = "groundSE",
    [2] = "groundSW",
    [3] = "groundS",
    [4] = "groundNW",
    [5] = "groundDiNW",
    [6] = "groundW",
    [7] = "groundCoNE",
    [8] = "groundNE",
    [9] = "groundE",
    [10] = "groundDiNE",
    [11] = "groundCoNW",
    [12] = "groundN",
    [13] = "groundCoSW",
    [14] = "groundCoSE",
    [15] = "groundX",
}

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

---Choose the stage-1/stage-2 cap tile ID for cell `(c, r)` inside `capLookup`.
---Resolves concave inner corners (`capXcNW/NE/SW/SE`) when all 4 cardinal neighbors are present
---and a diagonal neighbor is missing.
---@param capLookup table<integer, table<integer, boolean>>
---@param capSet TileAtlasSet
---@param c integer
---@param r integer
---@param mask integer 4-bit cardinal mask (N=1, E=2, S=4, W=8).
---@return string
local function classifyCapTile(capLookup, capSet, c, r, mask)
    if mask == 15 then
        if not inLookup(capLookup, c - 1, r - 1) and capSet.quads.capXcNW then
            return "capXcNW"
        elseif not inLookup(capLookup, c + 1, r - 1) and capSet.quads.capXcNE then
            return "capXcNE"
        elseif not inLookup(capLookup, c - 1, r + 1) and capSet.quads.capXcSW then
            return "capXcSW"
        elseif not inLookup(capLookup, c + 1, r + 1) and capSet.quads.capXcSE then
            return "capXcSE"
        end
    end
    return CAP_MASK_NAMES[mask]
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
    local elevation = cluster.apex * TILE_Z
    local basePx = cluster.base * TILE_Z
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
                    local tileId = classifyCapTile(capLookup, capSet, c, r, mask)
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
                        tileId = tileId,
                        tileset = material.capTileset,
                        clusterId = cluster.id,
                        capGroupId = capGroupId,
                        supportClusterIds = cluster.supportClusterIds,
                        columnRun = run,
                    }

                    -- Optional cap seam overlays when the tileset defines seam sub-quads.
                    if hasCapSeam then
                        local seamChecks = {
                            { "capSeamNW", -1, -1, 0, 0 },
                            { "capSeamNE", 1, -1, tileW / 2, 0 },
                            { "capSeamSW", -1, 1, 0, tileH / 2 },
                            { "capSeamSE", 1, 1, tileW / 2, tileH / 2 },
                        }
                        for si = 1, 4 do
                            local seam = seamChecks[si]
                            local seamName = seam[1]
                            if capSet.quads[seamName]
                                and isCoveredAbove(mapData, c + seam[2], r + seam[3], cluster.apex)
                            then
                                local _, _, sw, sh = capSet.quads[seamName]:getViewport()
                                outTiles[#outTiles + 1] = {
                                    x = (c - 1) * tileW + seam[4],
                                    y = (r - 1) * tileH - elevation + seam[5],
                                    width = sw,
                                    height = sh,
                                    sortY = r * tileH,
                                    elevation = elevation,
                                    base = basePx,
                                    apex = cluster.apex,
                                    layer = "topSeam",
                                    typePriority = PRIORITY_TOP_SEAM,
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
                            typePriority = PRIORITY_CAP,
                            tileId = CAP_MASK_NAMES[lipMask],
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

---Emit bottom-anchored wall tiles, wall-face records, and `capBacking` underlays for one cluster.
---@param mapData MapData
---@param cluster CompiledCluster
---@param capLookup table<integer, table<integer, boolean>>
---@param material BlockMaterial
---@param clusters CompiledCluster[]
---@param clusterCapGroup table<integer, integer>
---@param surfaceClusterIds table<integer, table<integer, table<integer, integer>>>
---@param outTiles CompiledTileRecord[]
---@param wallEntries {col: integer, row: integer, isBottom: boolean, record: CompiledTileRecord}[]
---@param wallFaces table<integer, WallFaceRecord[]>
---@param capBackingByCell table<integer, table<integer, table<integer, CompiledTileRecord>>>
---@return nil
local function emitClusterWalls(
    mapData,
    cluster,
    capLookup,
    material,
    clusters,
    clusterCapGroup,
    surfaceClusterIds,
    outTiles,
    wallEntries,
    wallFaces,
    capBackingByCell
)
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
                    local tuck = inLookup(capLookup, c, r - 1) and wallTuck or 0
                    local wallRows = math.ceil((face.dropPx + tuck) / tileH)
                    local wallTopY = r * tileH - face.floorZ * TILE_Z - wallRows * tileH
                    local run = cluster.columnRuns[r][c]

                    -- Record exposed wall face for editor wall picking and future wall stickers.
                    local colFaces = wallFaces[c]
                    if not colFaces then
                        colFaces = {}
                        wallFaces[c] = colFaces
                    end
                    colFaces[#colFaces + 1] = {
                        row = r,
                        apex = cluster.apex,
                        floorZ = face.floorZ,
                        top = r * tileH - cluster.apex * TILE_Z,
                        bottom = r * tileH - face.floorZ * TILE_Z,
                        clusterId = cluster.id,
                    }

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
                                        y = (r - 1) * tileH - face.floorZ * TILE_Z,
                                        width = lowerCapSet.tileWidth,
                                        height = lowerCapSet.tileHeight,
                                        sortY = r * tileH,
                                        elevation = face.floorZ * TILE_Z,
                                        base = basePx,
                                        apex = face.floorZ,
                                        layer = "capBacking",
                                        typePriority = PRIORITY_CAP_BACKING,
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
                            typePriority = PRIORITY_WALL,
                            tileId = classifyWallTile(isBottom, hasLeft, hasRight),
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

        rec.tileId = classifyWallTile(entry.isBottom, leftMatch ~= nil, rightMatch ~= nil)

        -- Optional wall seam overlays when the tileset supplies `wallSeamNW/NE/SW/SE`.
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
                typePriority = PRIORITY_WALL_SEAM,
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
                typePriority = PRIORITY_WALL_SEAM,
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
local function resolveTerrainReceiver(mapData, surfaceClusterIds, capBackingByCell, col, row, z)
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

---Return true if cell `(col, row)` has a visible surface or `capBacking` underlay that receives terrain paint at height `z`.
---@param mapData MapData
---@param compiled CompiledMap
---@param col integer
---@param row integer
---@param z integer
---@return boolean
function mapCompiler.canCellReceiveTerrain(mapData, compiled, col, row, z)
    if not compiled then
        return false
    end
    return resolveTerrainReceiver(mapData, compiled.surfaceClusterIds, compiled.capBackingByCell, col, row, z) ~= nil
end

---Return true if painting dual-grid vertex `(vx, vy)` at height `z` touches at least one receiving cell.
---@param mapData MapData
---@param compiled CompiledMap
---@param vx integer
---@param vy integer
---@param z integer
---@return boolean
function mapCompiler.canVertexReceiveTerrain(mapData, compiled, vx, vy, z)
    if not compiled or not mapData:inVertexBounds(vx, vy) then
        return false
    end
    return mapCompiler.canCellReceiveTerrain(mapData, compiled, vx - 1, vy - 1, z)
        or mapCompiler.canCellReceiveTerrain(mapData, compiled, vx, vy - 1, z)
        or mapCompiler.canCellReceiveTerrain(mapData, compiled, vx, vy, z)
        or mapCompiler.canCellReceiveTerrain(mapData, compiled, vx - 1, vy, z)
end

---Resolve a non-zero dual-grid corner mask (`SE=1, SW=2, NW=4, NE=8`) into 1 or 2 tile names for `tilesetId`.
---Automatically falls back to two opposite corner quads if the tileset lacks diagonal saddle art.
---@param mask integer 1..15
---@param tilesetId string
---@return string[] tileIds
function mapCompiler.classifyTerrainMask(mask, tilesetId)
    local primary = TERRAIN_MASK_NAMES[mask]
    if not primary then
        return {}
    end
    if TileAtlas.hasQuad(tilesetId, primary) then
        return { primary }
    end
    if mask == 5 then
        return { "groundSE", "groundNW" }
    elseif mask == 10 then
        return { "groundSW", "groundNE" }
    end
    return {}
end

---Compile vertex-authored dual-grid terrain paint into `flatGroundTerrain` (`z == 0`) and `elevatedTerrain` (`z > 0`).
---Paint only emits where a receiving surface (ground, exposed cluster cap, or `capBacking` underlay) exists at `z`.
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
                -- Accumulate 4-corner bitmasks per `(terrainType, row, col)`.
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

                        local stamps = {
                            { vx - 1, vy - 1, 1 }, -- SE
                            { vx, vy - 1, 2 }, -- SW
                            { vx, vy, 4 }, -- NW
                            { vx - 1, vy, 8 }, -- NE
                        }
                        for si = 1, 4 do
                            local c, r, bit = stamps[si][1], stamps[si][2], stamps[si][3]
                            if mapData:inBounds(c, r) then
                                local rowMasks = byRow[r]
                                if not rowMasks then
                                    rowMasks = {}
                                    byRow[r] = rowMasks
                                end
                                rowMasks[c] = (rowMasks[c] or 0) + bit
                            end
                        end
                    end
                end

                table.sort(typeNames)
                local layerPriority = TERRAIN_LAYER_PRIORITY[paintLayer]
                local underlayPriority = PRIORITY_CAP_BACKING
                    + TERRAIN_UNDERLAY_FRAC[paintLayer] * (PRIORITY_WALL - PRIORITY_CAP_BACKING)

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
                            local tileIds = mapCompiler.classifyTerrainMask(mask, tilesetId)

                            if #tileIds > 0 then
                                local receiverKind, receiver = resolveTerrainReceiver(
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
                                    local elevation = z * TILE_Z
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
                                    local elevation = z * TILE_Z
                                    for ki = 1, #tileIds do
                                        elevatedTerrain[#elevatedTerrain + 1] = {
                                            x = (c - 1) * tileW,
                                            y = (r - 1) * tileH - elevation,
                                            width = set.tileWidth,
                                            height = set.tileHeight,
                                            sortY = r * tileH,
                                            elevation = elevation,
                                            base = cluster.base * TILE_Z,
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

---Compile `mapData` into clusters, cap groups, ground-plane block colliders, tile records,
---wall faces, terrain paint, and column runs.
---@param mapData MapData
---@return CompiledMap
function mapCompiler.compile(mapData)
    local clusters, surfaceClusterIds = buildClusters(mapData)
    local clusterCapGroup, capGroupLookupByCluster = buildCapGroups(clusters)
    local colliders = buildColliders(mapData, clusters)
    local columnRuns = buildColumnRuns(mapData, clusters)

    local flatGroundTiles = {}
    local flatGroundTerrain = {}
    local flatGroundStickers = {}
    local elevatedTiles = {}
    local elevatedTerrain = {}
    local elevatedStickers = {}
    local overheadTiles = {}

    local wallEntries = {}
    local wallFaces = {}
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
            capLookup,
            material,
            clusters,
            clusterCapGroup,
            surfaceClusterIds,
            elevatedTiles,
            wallEntries,
            wallFaces,
            capBackingByCell
        )
    end

    joinWalls(wallEntries, elevatedTiles)

    for _, faces in pairs(wallFaces) do
        table.sort(faces, function(a, b)
            if a.row ~= b.row then
                return a.row < b.row
            end
            return a.apex < b.apex
        end)
    end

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
        width = mapData.width,
        height = mapData.height,
        tileWidth = mapData.tileWidth,
        tileHeight = mapData.tileHeight,
        maxApex = mapData.maxApex,
        topOverhangPx = topOverhangPx,
        clusters = clusters,
        clusterCapGroup = clusterCapGroup,
        surfaceClusterIds = surfaceClusterIds,
        capBackingByCell = capBackingByCell,
        wallFaces = wallFaces,
        colliders = colliders,
        columnRuns = columnRuns,
        flatGroundTiles = flatGroundTiles,
        flatGroundTerrain = flatGroundTerrain,
        flatGroundStickers = flatGroundStickers,
        elevatedTiles = elevatedTiles,
        elevatedTerrain = elevatedTerrain,
        elevatedStickers = elevatedStickers,
        overheadTiles = overheadTiles,
    }
end

return mapCompiler
