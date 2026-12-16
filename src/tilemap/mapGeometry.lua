---Pure geometry pass for custom tilemaps (zero graphics or `TileAtlas` dependency).
---Derives clusters, support links, ground-plane block colliders, north-to-south column runs,
---surface cluster lookups, and exposed south cliff wall faces directly from `MapData`.

local grid = require("src.tilemap.grid")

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
---@field top number Ground-plane top Y in pixels.
---@field bottom number Ground-plane bottom Y in pixels.
---@field elevation number Surface elevation in pixels (`apex * TILE_Z`).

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

---@class SouthFaceCell
---@field floorZ integer Height where the wall meets the surface below (`TILE_Z` steps).
---@field dropPx number Vertical cliff drop height in pixels.

---@class CompiledGeometry
---@field width integer
---@field height integer
---@field tileWidth integer
---@field tileHeight integer
---@field maxApex integer
---@field clusters CompiledCluster[]
---@field surfaceClusterIds table<integer, table<integer, table<integer, integer>>>
---@field colliders BlockColliderRect[]
---@field wallFaces table<integer, WallFaceRecord[]> Exposed cliff faces indexed by 1-based column.
---@field southFacesByCluster table<integer, table<integer, table<integer, SouthFaceCell>>> `[clusterId][row][col] = SouthFaceCell`.

---@class mapGeometry
local mapGeometry = {}

local CARDINAL_OFFSETS = grid.cardinalOffsets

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
        if
            layer.bottom == seed.bottom
            and layer.top == seed.top
            and layer.type == seed.type
            and layer.variant == seed.variant
        then
            return layer
        end
    end
    return nil
end

---Return true if cell `(col, row)` has a layer spanning above `apex` (`bottom <= apex and top > apex`).
---@param mapData MapData
---@param col integer
---@param row integer
---@param apex integer
---@return boolean covered
---@return BlockLayer? layer The covering layer, for matching visible wall art.
function mapGeometry.isCoveredAbove(mapData, col, row, apex)
    local cell = mapData:getCell(col, row)
    if not cell then
        return false
    end
    local layers = cell.layers
    for i = 1, #layers do
        local layer = layers[i]
        if layer.bottom <= apex and layer.top > apex then
            return true, layer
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

    -- Each lower layer can meet the current base at most once.
    local current = base
    for i = #cell.layers, 1, -1 do
        local layer = cell.layers[i]
        if layer.top == current then
            current = layer.bottom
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

                        local bounds = cluster.bounds
                        bounds.minC, bounds.maxC = math.min(bounds.minC, cc), math.max(bounds.maxC, cc)
                        bounds.minR, bounds.maxR = math.min(bounds.minR, cr), math.max(bounds.maxR, cr)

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
                local lowerId = grid.atHeight(surfaceClusterIds, cc, cr, cluster.base)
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
        local rects = grid.packRectangles(cluster.lookup)
        local basePx = Height.toPixels(cluster.base)
        local topPx = Height.toPixels(cluster.apex)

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
local function buildColumnRuns(mapData, clusters)
    local height = mapData.tileHeight
    for _, cluster in ipairs(clusters) do
        local bounds = cluster.bounds
        for c = bounds.minC, bounds.maxC do
            local run
            for r = bounds.minR, bounds.maxR do
                if grid.contains(cluster.lookup, c, r) then
                    run = run
                        or {
                            clusterId = cluster.id,
                            col = c,
                            top = (r - 1) * height,
                            elevation = Height.toPixels(cluster.apex),
                        }
                    run.bottom = r * height
                    cluster.columnRuns[r] = cluster.columnRuns[r] or {}
                    cluster.columnRuns[r][c] = run
                else
                    run = nil
                end
            end
        end
    end
end

---Derive exposed south cliff faces for every cluster (used by both wall tile emission and editor wall picking).
---@param mapData MapData
---@param clusters CompiledCluster[]
---@return table<integer, WallFaceRecord[]> wallFaces
---@return table<integer, table<integer, table<integer, SouthFaceCell>>> southFacesByCluster
local function buildWallFaces(mapData, clusters)
    local tileH = mapData.tileHeight
    local wallFaces = {}
    local southFacesByCluster = {}

    for i = 1, #clusters do
        local cluster = clusters[i]
        local lookup = cluster.lookup
        local faces = {}
        southFacesByCluster[cluster.id] = faces

        for r = cluster.bounds.minR, cluster.bounds.maxR do
            local rowLookup = lookup[r]
            if rowLookup then
                for c = cluster.bounds.minC, cluster.bounds.maxC do
                    if
                        rowLookup[c]
                        and not grid.contains(lookup, c, r + 1)
                        and not hasFlushWallAbove(mapData, c, r, cluster.apex)
                    then
                        local stackBase = findStackBase(mapData, c, r, cluster.base)
                        local southFloor = findSouthFloor(mapData, c, r, cluster.apex, stackBase)
                        local floorZ = math.max(southFloor, stackBase)
                        local dropPx = math.max(0, Height.toPixels(cluster.apex - floorZ))
                        if dropPx > 0 then
                            faces[r] = faces[r] or {}
                            faces[r][c] = { floorZ = floorZ, dropPx = dropPx }

                            local colFaces = wallFaces[c]
                            if not colFaces then
                                colFaces = {}
                                wallFaces[c] = colFaces
                            end
                            colFaces[#colFaces + 1] = {
                                row = r,
                                apex = cluster.apex,
                                floorZ = floorZ,
                                top = r * tileH - Height.toPixels(cluster.apex),
                                bottom = r * tileH - Height.toPixels(floorZ),
                                clusterId = cluster.id,
                            }
                        end
                    end
                end
            end
        end
    end

    for _, colFaces in pairs(wallFaces) do
        table.sort(colFaces, function(a, b)
            if a.row ~= b.row then
                return a.row < b.row
            end
            return a.apex < b.apex
        end)
    end

    return wallFaces, southFacesByCluster
end

---Compile pure spatial geometry (clusters, colliders, column runs, surface IDs, and cliff wall faces)
---without touching `TileAtlas` or `love.graphics`.
---@param mapData MapData
---@return CompiledGeometry
function mapGeometry.compile(mapData)
    local clusters, surfaceClusterIds = buildClusters(mapData)
    local colliders = buildColliders(mapData, clusters)
    buildColumnRuns(mapData, clusters)
    local wallFaces, southFacesByCluster = buildWallFaces(mapData, clusters)

    return {
        width = mapData.width,
        height = mapData.height,
        tileWidth = mapData.tileWidth,
        tileHeight = mapData.tileHeight,
        maxApex = mapData.maxApex,
        clusters = clusters,
        surfaceClusterIds = surfaceClusterIds,
        colliders = colliders,
        wallFaces = wallFaces,
        southFacesByCluster = southFacesByCluster,
    }
end

return mapGeometry
