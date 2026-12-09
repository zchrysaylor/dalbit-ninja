---Authoritative in-memory and serializable representation of a custom tilemap room.
---Stores height-interval blocks in a fixed-bounds cell matrix, dual-grid vertex terrain paint,
---optional flat height-0/overhead layers, stickers, authored spawn records, and room properties.
---Pure saved/authored state only: compiled geometry and runtime platforms live in `MapQuery`.

local serialize = require("src.engine.serialize")

---@class BlockSpec
---@field x integer 1-based start column.
---@field y integer 1-based start row.
---@field xSpan? integer Footprint width in cells. Defaults to 1.
---@field ySpan? integer Footprint height in cells. Defaults to 1.
---@field z? integer Bottom height in `TILE_Z` steps. Defaults to 0.
---@field zSpan? integer Thickness in `TILE_Z` steps. Defaults to 1.
---@field type string Block material ID (e.g. `"sod"`, `"clay"`, `"stone"`).
---@field variant? integer 1-based material variant. Defaults to 1.

---@class BlockLayer
---@field bottom integer Bottom height in `TILE_Z` steps (inclusive).
---@field top integer Top height in `TILE_Z` steps (exclusive).
---@field type string Block material ID.
---@field variant integer 1-based material variant.

---@class MapCell
---@field apex integer Highest `top` across `layers`, or 0 when empty.
---@field layers BlockLayer[] Non-overlapping vertical intervals sorted ascending by `bottom`.

---@class FlatTileSpec
---@field col integer 1-based column.
---@field row integer 1-based row.
---@field tileset string Tileset ID in `TileAtlas`.
---@field tile string Semantic tile name in `tileset`.

---@class StickerSpec
---@field sprite string Sticker ID in `TileAtlas`.
---@field x number Ground-plane X position in pixels.
---@field y number Ground-plane Y position in pixels.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.

---@class TerrainSpec
---@field vx integer 1-based start vertex column (`1 .. width + 1`).
---@field vy integer 1-based start vertex row (`1 .. height + 1`).
---@field vxSpan? integer Width in vertices. Defaults to 1.
---@field vySpan? integer Height in vertices. Defaults to 1.
---@field z? integer Surface height in `TILE_Z` steps. Defaults to 0.
---@field layer? "floor"|"grit"|"turf"|"accent" Paint layer. Defaults to `"floor"`.
---@field type string Terrain material ID in `TileAtlas` (e.g. `"dirt"`, `"dirtDark"`, `"sand"`).

---@class SpawnPointSpec
---@field id string Registry key (e.g. `"pointChest"`, `"pointCamoRed"`).
---@field x number Ground-plane X anchor in pixels.
---@field y number Ground-plane Y anchor in pixels.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.

---@class WarpSpawnSpec
---@field id string Warp destination key in `MapTransitions`.
---@field x number Top-left X in pixels.
---@field y number Top-left Y in pixels.
---@field width number Trigger width in pixels.
---@field height number Trigger height in pixels.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.

---@class BarrierSpawnSpec
---@field x number Top-left X in pixels.
---@field y number Top-left Y in pixels.
---@field width number Barrier width in pixels.
---@field height number Barrier height in pixels.

---@class MapSpawns
---@field husks SpawnPointSpec[]
---@field souls SpawnPointSpec[]
---@field warps WarpSpawnSpec[]
---@field barriers BarrierSpawnSpec[]

---@class MapSpawnsDef
---@field husks? SpawnPointSpec[]
---@field souls? SpawnPointSpec[]
---@field warps? WarpSpawnSpec[]
---@field barriers? BarrierSpawnSpec[]

---@class DefaultSpawnSpec
---@field x number Ground-plane X in pixels.
---@field y number Ground-plane Y in pixels.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.

---@class MapDef
---@field version integer Schema version (currently 1).
---@field width integer Room width in cells.
---@field height integer Room height in cells.
---@field tileWidth? integer Tile footprint width in pixels. Defaults to 16.
---@field tileHeight? integer Tile footprint height in pixels. Defaults to 16.
---@field defaultSpawn? DefaultSpawnSpec Default player spawn.
---@field groundBlock? string Height-0 fill material ID or `"none"`. Defaults to `"sod"`.
---@field properties? table<string, any> Optional room metadata bag (e.g. `bgColor`).
---@field blocks? BlockSpec[] Packed 3D block boxes.
---@field terrain? TerrainSpec[] Packed dual-grid terrain vertex rectangles.
---@field layers? {ground?: FlatTileSpec[], overhead?: FlatTileSpec[]} Optional flat height-0/overhead tile lists.
---@field stickers? StickerSpec[] Free-placed surface decals.
---@field spawns? MapSpawnsDef Authored entity/warp/barrier spawn records.

---@class PackedRect
---@field x integer
---@field y integer
---@field xSpan integer
---@field ySpan integer

---@class MapData
---@field version integer
---@field name string
---@field width integer
---@field height integer
---@field tileWidth integer
---@field tileHeight integer
---@field defaultSpawn DefaultSpawnSpec
---@field groundBlock string
---@field properties table<string, any>
---@field matrix MapCell[][] Dense 1-based `[row][col]` grid of vertical block intervals.
---@field maxApex integer Maximum `top` height across all cells (in `TILE_Z` steps).
---@field terrain table<integer, table<string, table<integer, table<integer, string>>>> Sparse `[z][layer][vy][vx] = terrainType` vertex paint store.
---@field layers {ground: FlatTileSpec[], overhead: FlatTileSpec[]}
---@field stickers StickerSpec[]
---@field spawns MapSpawns
local MapData = {}
MapData.__index = MapData

local DEFAULT_TILE_SIZE = 16

---Ordered dual-grid terrain paint layers drawn from bottom to top on a receiving surface.
---@type string[]
MapData.TERRAIN_LAYERS = { "floor", "grit", "turf", "accent" }

local TERRAIN_LAYER_ORDER = {
    floor = 1,
    grit = 2,
    turf = 3,
    accent = 4,
}

local PREFERRED_KEY_ORDER = {
    version = 1,
    width = 2,
    height = 3,
    tileWidth = 4,
    tileHeight = 5,
    defaultSpawn = 6,
    groundBlock = 7,
    properties = 8,
    blocks = 9,
    terrain = 10,
    layers = 11,
    stickers = 12,
    spawns = 13,
    id = 14,
    sprite = 15,
    type = 16,
    variant = 17,
    layer = 18,
    tileset = 19,
    tile = 20,
    col = 21,
    row = 22,
    vx = 23,
    vy = 24,
    vxSpan = 25,
    vySpan = 26,
    x = 27,
    y = 28,
    xSpan = 29,
    ySpan = 30,
    z = 31,
    zSpan = 32,
    apex = 33,
    ground = 34,
    overhead = 35,
    husks = 36,
    souls = 37,
    warps = 38,
    barriers = 39,
}

---Return whether two half-open height intervals `[b1, t1)` and `[b2, t2)` overlap.
---@param b1 integer
---@param t1 integer
---@param b2 integer
---@param t2 integer
---@return boolean
local function intervalsOverlap(b1, t1, b2, t2)
    return b1 < t2 and t1 > b2
end

---Sort integer keys of a table ascending and return them in an array.
---@param tbl table<integer, any>
---@return integer[]
local function sortedIntKeys(tbl)
    local keys = {}
    for k in pairs(tbl) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    return keys
end

---Recursively copy a plain data value (tables and scalars) for map metadata isolation.
---@param value any
---@return any
local function deepCopyPlain(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for k, v in pairs(value) do
        copy[k] = deepCopyPlain(v)
    end
    return copy
end

---Copy an array of flat record tables using `copyFn` (defaults to `Util.shallowCopy`).
---@generic T : table
---@param list? T[]
---@param copyFn? fun(item: T): T
---@return T[]
local function copyRecordList(list, copyFn)
    local out = {}
    if not list then
        return out
    end
    local copier = copyFn or Util.shallowCopy
    for i = 1, #list do
        out[i] = copier(list[i])
    end
    return out
end

---Normalize and copy a single `StickerSpec` record.
---@param s StickerSpec
---@return StickerSpec
local function copyStickerRecord(s)
    return {
        sprite = s.sprite,
        x = s.x,
        y = s.y,
        apex = s.apex or 0,
    }
end

---Copy a `layers` section (`ground`, `overhead`) into fresh tables.
---@param layers? {ground?: FlatTileSpec[], overhead?: FlatTileSpec[]}
---@return {ground: FlatTileSpec[], overhead: FlatTileSpec[]}
local function copyLayersSection(layers)
    local src = layers or {}
    return {
        ground = copyRecordList(src.ground),
        overhead = copyRecordList(src.overhead),
    }
end

---Copy a `spawns` section (`husks`, `souls`, `warps`, `barriers`) into fresh tables.
---@param spawns? MapSpawnsDef
---@return MapSpawns
local function copySpawnsSection(spawns)
    local src = spawns or {}
    return {
        husks = copyRecordList(src.husks),
        souls = copyRecordList(src.souls),
        warps = copyRecordList(src.warps),
        barriers = copyRecordList(src.barriers),
    }
end

---Greedily pack a sparse boolean `[row][col] = true` lookup into non-overlapping rectangles.
---Deterministic: scans rows ascending, columns ascending, extending right then down.
---@param lookup table<integer, table<integer, boolean>>
---@return PackedRect[]
function MapData.packRectangles(lookup)
    local visited = {}
    local rects = {}
    local rows = sortedIntKeys(lookup)

    for ri = 1, #rows do
        local r = rows[ri]
        local cols = sortedIntKeys(lookup[r])
        for ci = 1, #cols do
            local c = cols[ci]
            if not (visited[r] and visited[r][c]) then
                local cEnd = c
                while lookup[r][cEnd + 1] and not (visited[r] and visited[r][cEnd + 1]) do
                    cEnd = cEnd + 1
                end

                local rEnd = r
                while true do
                    local nextR = rEnd + 1
                    local nextRow = lookup[nextR]
                    if not nextRow then
                        break
                    end
                    local canExtend = true
                    for cc = c, cEnd do
                        if not nextRow[cc] or (visited[nextR] and visited[nextR][cc]) then
                            canExtend = false
                            break
                        end
                    end
                    if not canExtend then
                        break
                    end
                    rEnd = nextR
                end

                for rr = r, rEnd do
                    visited[rr] = visited[rr] or {}
                    for cc = c, cEnd do
                        visited[rr][cc] = true
                    end
                end

                rects[#rects + 1] = {
                    x = c,
                    y = r,
                    xSpan = cEnd - c + 1,
                    ySpan = rEnd - r + 1,
                }
            end
        end
    end

    return rects
end

---Recompute `self.maxApex` across the entire cell matrix.
---@return nil
function MapData:recomputeMaxApex()
    local maxApex = 0
    for r = 1, self.height do
        local row = self.matrix[r]
        for c = 1, self.width do
            if row[c].apex > maxApex then
                maxApex = row[c].apex
            end
        end
    end
    self.maxApex = maxApex
end

---Return whether cell `(col, row)` lies within the explicit room bounds.
---@param col integer
---@param row integer
---@return boolean
function MapData:inBounds(col, row)
    return col >= 1 and col <= self.width and row >= 1 and row <= self.height
end

---Return whether dual-grid vertex `(vx, vy)` lies within the room's vertex bounds (`1..width+1`, `1..height+1`).
---@param vx integer
---@param vy integer
---@return boolean
function MapData:inVertexBounds(vx, vy)
    return vx >= 1 and vx <= self.width + 1 and vy >= 1 and vy <= self.height + 1
end

---Return the terrain type painted at vertex `(vx, vy)` on `(z, layer)`, or nil if unpainted.
---@param vx integer
---@param vy integer
---@param z? integer Defaults to 0.
---@param layer? string Defaults to `"floor"`.
---@return string?
function MapData:getTerrainVertex(vx, vy, z, layer)
    local byZ = self.terrain[z or 0]
    local byLayer = byZ and byZ[layer or "floor"]
    local byVy = byLayer and byLayer[vy]
    return byVy and byVy[vx] or nil
end

---Set (or clear with `nil`) the terrain type at vertex `(vx, vy)` on `(z, layer)`.
---Prunes empty intermediate subtables and returns whether the vertex changed.
---@param vx integer
---@param vy integer
---@param z integer
---@param layer string
---@param terrainType? string
---@return boolean changed
function MapData:setTerrainVertex(vx, vy, z, layer, terrainType)
    assert(
        self:inVertexBounds(vx, vy),
        string.format(
            "Terrain vertex (%d, %d) is outside vertex bounds (%dx%d)",
            vx,
            vy,
            self.width + 1,
            self.height + 1
        )
    )
    assert(z >= 0, "Terrain z must be >= 0")
    assert(TERRAIN_LAYER_ORDER[layer], "Unknown terrain layer: " .. tostring(layer))

    local byZ = self.terrain[z]
    if terrainType == nil then
        local byLayer = byZ and byZ[layer]
        local byVy = byLayer and byLayer[vy]
        if not byVy or byVy[vx] == nil then
            return false
        end
        byVy[vx] = nil
        if next(byVy) == nil then
            byLayer[vy] = nil
            if next(byLayer) == nil then
                byZ[layer] = nil
                if next(byZ) == nil then
                    self.terrain[z] = nil
                end
            end
        end
        return true
    end

    if not byZ then
        byZ = {}
        self.terrain[z] = byZ
    end
    local byLayer = byZ[layer]
    if not byLayer then
        byLayer = {}
        byZ[layer] = byLayer
    end
    local byVy = byLayer[vy]
    if not byVy then
        byVy = {}
        byLayer[vy] = byVy
    end
    if byVy[vx] == terrainType then
        return false
    end
    byVy[vx] = terrainType
    return true
end

---Expand a `TerrainSpec` vertex rectangle into `self.terrain`.
---@param spec TerrainSpec
---@return nil
function MapData:addTerrainRect(spec)
    local vxSpan = spec.vxSpan or 1
    local vySpan = spec.vySpan or 1
    local z = spec.z or 0
    local layer = spec.layer or "floor"

    assert(spec.type, "Terrain spec must specify a terrain type")
    assert(vxSpan >= 1 and vySpan >= 1, "Terrain vxSpan and vySpan must be >= 1")
    assert(z >= 0, "Terrain z must be >= 0")
    assert(TERRAIN_LAYER_ORDER[layer], "Unknown terrain layer: " .. tostring(layer))

    for vy = spec.vy, spec.vy + vySpan - 1 do
        for vx = spec.vx, spec.vx + vxSpan - 1 do
            self:setTerrainVertex(vx, vy, z, layer, spec.type)
        end
    end
end

---Pack the sparse terrain vertex store into deterministic `TerrainSpec` rectangles (omitting defaults).
---@return TerrainSpec[]
function MapData:collectTerrain()
    ---@type table<string, {z: integer, layer: string, type: string, lookup: table<integer, table<integer, boolean>>}>
    local buckets = {}

    for z, byLayer in pairs(self.terrain) do
        for layer, byVy in pairs(byLayer) do
            for vy, byVx in pairs(byVy) do
                for vx, terrainType in pairs(byVx) do
                    local key = string.format("%d:%s:%s", z, layer, terrainType)
                    local bucket = buckets[key]
                    if not bucket then
                        bucket = { z = z, layer = layer, type = terrainType, lookup = {} }
                        buckets[key] = bucket
                    end
                    bucket.lookup[vy] = bucket.lookup[vy] or {}
                    bucket.lookup[vy][vx] = true
                end
            end
        end
    end

    local terrain = {}
    for _, bucket in pairs(buckets) do
        local rects = MapData.packRectangles(bucket.lookup)
        for i = 1, #rects do
            local rect = rects[i]
            local spec = {
                vx = rect.x,
                vy = rect.y,
                type = bucket.type,
            }
            if rect.xSpan > 1 then
                spec.vxSpan = rect.xSpan
            end
            if rect.ySpan > 1 then
                spec.vySpan = rect.ySpan
            end
            if bucket.z > 0 then
                spec.z = bucket.z
            end
            if bucket.layer ~= "floor" then
                spec.layer = bucket.layer
            end
            terrain[#terrain + 1] = spec
        end
    end

    table.sort(terrain, function(a, b)
        local az, bz = a.z or 0, b.z or 0
        if az ~= bz then
            return az < bz
        end
        local al = TERRAIN_LAYER_ORDER[a.layer or "floor"] or 99
        local bl = TERRAIN_LAYER_ORDER[b.layer or "floor"] or 99
        if al ~= bl then
            return al < bl
        end
        if a.vy ~= b.vy then
            return a.vy < b.vy
        end
        if a.vx ~= b.vx then
            return a.vx < b.vx
        end
        return a.type < b.type
    end)

    return terrain
end

---Return the `MapCell` at `(col, row)`, or nil if out of bounds.
---@param col integer
---@param row integer
---@return MapCell?
function MapData:getCell(col, row)
    if not self:inBounds(col, row) then
        return nil
    end
    return self.matrix[row][col]
end

---Insert a single block layer interval into cell `(col, row)`, asserting bounds and non-overlap.
---@param col integer
---@param row integer
---@param layer BlockLayer
---@return nil
function MapData:insertLayer(col, row, layer)
    assert(
        self:inBounds(col, row),
        string.format("Block cell (%d, %d) is outside map bounds (%dx%d)", col, row, self.width, self.height)
    )
    assert(layer.bottom >= 0 and layer.top > layer.bottom, "Invalid block vertical interval")

    local cell = self.matrix[row][col]
    local layers = cell.layers
    local insertAt = #layers + 1

    for i = 1, #layers do
        local existing = layers[i]
        assert(
            not intervalsOverlap(layer.bottom, layer.top, existing.bottom, existing.top),
            string.format(
                "Overlapping block interval [%d, %d) with [%d, %d) at cell (%d, %d)",
                layer.bottom,
                layer.top,
                existing.bottom,
                existing.top,
                col,
                row
            )
        )
        if layer.bottom < existing.bottom and insertAt > i then
            insertAt = i
        end
    end

    table.insert(layers, insertAt, {
        bottom = layer.bottom,
        top = layer.top,
        type = layer.type,
        variant = layer.variant,
    })

    if layer.top > cell.apex then
        cell.apex = layer.top
    end
    if layer.top > self.maxApex then
        self.maxApex = layer.top
    end
end

---Expand a `BlockSpec` box into per-cell intervals in `self.matrix`.
---@param block BlockSpec
---@return nil
function MapData:addBlock(block)
    local xSpan = block.xSpan or 1
    local ySpan = block.ySpan or 1
    local z = block.z or 0
    local zSpan = block.zSpan or 1
    local variant = block.variant or 1

    assert(block.type, "Block must specify a material type")
    assert(xSpan >= 1 and ySpan >= 1, "Block xSpan and ySpan must be >= 1")
    assert(z >= 0 and zSpan >= 1, "Block z must be >= 0 and zSpan >= 1")

    local layer = {
        bottom = z,
        top = z + zSpan,
        type = block.type,
        variant = variant,
    }

    for r = block.y, block.y + ySpan - 1 do
        for c = block.x, block.x + xSpan - 1 do
            self:insertLayer(c, r, layer)
        end
    end
end

---Remove every layer at `(col, row)` whose `top > bottomCutoff` and update `apex`.
---@param col integer
---@param row integer
---@param bottomCutoff integer
---@return boolean removed
function MapData:removeLayersAtOrAbove(col, row, bottomCutoff)
    local cell = self:getCell(col, row)
    if not cell then
        return false
    end

    local removed = false
    for i = #cell.layers, 1, -1 do
        if cell.layers[i].top > bottomCutoff then
            table.remove(cell.layers, i)
            removed = true
        end
    end

    if removed then
        local newApex = 0
        for i = 1, #cell.layers do
            if cell.layers[i].top > newApex then
                newApex = cell.layers[i].top
            end
        end
        cell.apex = newApex
        self:recomputeMaxApex()
    end

    return removed
end

---Convert a ground-plane pixel point to 1-based cell coordinates `(col, row)`.
---@param x number
---@param y number
---@return integer col
---@return integer row
function MapData:worldToCell(x, y)
    return math.floor(x / self.tileWidth) + 1, math.floor(y / self.tileHeight) + 1
end

---Return the nominal map pixel width and height.
---@return number widthPx
---@return number heightPx
function MapData:getPixelDimensions()
    return self.width * self.tileWidth, self.height * self.tileHeight
end

---Pack the cell interval matrix back into deterministic `BlockSpec` rectangles (omitting defaults).
---@return BlockSpec[]
function MapData:collectBlocks()
    ---@type table<string, {meta: BlockLayer, lookup: table<integer, table<integer, boolean>>}>
    local buckets = {}

    for r = 1, self.height do
        local row = self.matrix[r]
        for c = 1, self.width do
            local layers = row[c].layers
            for i = 1, #layers do
                local layer = layers[i]
                local key = string.format("%d:%d:%s:%d", layer.bottom, layer.top, layer.type, layer.variant)
                local bucket = buckets[key]
                if not bucket then
                    bucket = { meta = layer, lookup = {} }
                    buckets[key] = bucket
                end
                bucket.lookup[r] = bucket.lookup[r] or {}
                bucket.lookup[r][c] = true
            end
        end
    end

    local blocks = {}
    for _, bucket in pairs(buckets) do
        local meta = bucket.meta
        local rects = MapData.packRectangles(bucket.lookup)
        for i = 1, #rects do
            local rect = rects[i]
            local spec = {
                x = rect.x,
                y = rect.y,
                type = meta.type,
            }
            if rect.xSpan > 1 then
                spec.xSpan = rect.xSpan
            end
            if rect.ySpan > 1 then
                spec.ySpan = rect.ySpan
            end
            if meta.bottom > 0 then
                spec.z = meta.bottom
            end
            local zSpan = meta.top - meta.bottom
            if zSpan > 1 then
                spec.zSpan = zSpan
            end
            if meta.variant ~= 1 then
                spec.variant = meta.variant
            end
            blocks[#blocks + 1] = spec
        end
    end

    table.sort(blocks, function(a, b)
        local az, bz = a.z or 0, b.z or 0
        if az ~= bz then
            return az < bz
        end
        local azs, bzs = a.zSpan or 1, b.zSpan or 1
        if azs ~= bzs then
            return azs < bzs
        end
        if a.y ~= b.y then
            return a.y < b.y
        end
        if a.x ~= b.x then
            return a.x < b.x
        end
        if a.type ~= b.type then
            return a.type < b.type
        end
        return (a.variant or 1) < (b.variant or 1)
    end)

    return blocks
end

---Build a plain serializable table containing only authoritative map data (never generated artifacts).
---@return MapDef
function MapData:toTable()
    local out = {
        version = self.version,
        width = self.width,
        height = self.height,
        tileWidth = self.tileWidth,
        tileHeight = self.tileHeight,
        defaultSpawn = {
            x = self.defaultSpawn.x,
            y = self.defaultSpawn.y,
            apex = self.defaultSpawn.apex or 0,
        },
        groundBlock = self.groundBlock,
        blocks = self:collectBlocks(),
        terrain = self:collectTerrain(),
        layers = copyLayersSection(self.layers),
        stickers = copyRecordList(self.stickers, copyStickerRecord),
        spawns = copySpawnsSection(self.spawns),
    }

    if next(self.properties) ~= nil then
        out.properties = deepCopyPlain(self.properties)
    end

    return out
end

---Return true if a block interval `[bottom, top)` can be placed at `(col, row)`.
---Requires bounds, non-overlap, and (unless `allowFloating`) either ground (`bottom == 0`) or a layer with `top == bottom`.
---@param col integer
---@param row integer
---@param bottom integer
---@param top integer
---@param allowFloating? boolean
---@return boolean
function MapData:canPlaceBlock(col, row, bottom, top, allowFloating)
    if not self:inBounds(col, row) or bottom < 0 or top <= bottom then
        return false
    end

    local cell = self.matrix[row][col]
    local layers = cell.layers
    local hasSupport = (bottom == 0) or (allowFloating == true)

    for i = 1, #layers do
        local existing = layers[i]
        if intervalsOverlap(bottom, top, existing.bottom, existing.top) then
            return false
        end
        if existing.top == bottom then
            hasSupport = true
        end
    end

    return hasSupport
end

---Append an authored sticker record to `self.stickers`.
---@param spec StickerSpec
---@return nil
function MapData:addSticker(spec)
    self.stickers[#self.stickers + 1] = copyStickerRecord(spec)
end

---Remove the closest sticker at `apex` within `radius` pixels of `(x, y)`.
---@param x number
---@param y number
---@param apex integer
---@param radius number
---@return boolean removed
function MapData:removeStickerNear(x, y, apex, radius)
    local bestIdx = nil
    local bestDistSq = radius * radius
    for i = 1, #self.stickers do
        local s = self.stickers[i]
        if (s.apex or 0) == apex then
            local distSq = Util.distanceSquared(s.x, s.y, x, y)
            if distSq <= bestDistSq then
                bestDistSq = distSq
                bestIdx = i
            end
        end
    end
    if not bestIdx then
        return false
    end
    table.remove(self.stickers, bestIdx)
    return true
end

---Append an authored spawn record (`"husks"` or `"souls"`) to `self.spawns`.
---@param kind "husks"|"souls"
---@param spec SpawnPointSpec
---@return nil
function MapData:addSpawn(kind, spec)
    local list = assert(self.spawns[kind], "Unknown spawn kind: " .. tostring(kind))
    list[#list + 1] = {
        id = spec.id,
        x = spec.x,
        y = spec.y,
        apex = spec.apex or 0,
    }
end

---Remove the closest authored spawn record of `kind` at `apex` within `radius` pixels of `(x, y)`.
---@param kind "husks"|"souls"
---@param x number
---@param y number
---@param apex integer
---@param radius number
---@return boolean removed
function MapData:removeSpawnNear(kind, x, y, apex, radius)
    local list = assert(self.spawns[kind], "Unknown spawn kind: " .. tostring(kind))
    local bestIdx = nil
    local bestDistSq = radius * radius
    for i = 1, #list do
        local s = list[i]
        if (s.apex or 0) == apex then
            local distSq = Util.distanceSquared(s.x, s.y, x, y)
            if distSq <= bestDistSq then
                bestDistSq = distSq
                bestIdx = i
            end
        end
    end
    if not bestIdx then
        return false
    end
    table.remove(list, bestIdx)
    return true
end

---Write deterministic Lua source to `maps/<mapName>.lua` (in the workspace in dev mode, or LÖVE save dir when fused).
---@param mapName? string Defaults to `self.name`.
---@return boolean ok
---@return string pathOrErr
function MapData:save(mapName)
    local targetName = mapName or self.name
    assert(targetName and targetName ~= "", "MapData:save requires a map name")
    local content = self:serialize()
    local relPath = "maps/" .. targetName .. ".lua"

    if not love.filesystem.isFused() then
        local absPath = love.filesystem.getSource() .. "/" .. relPath
        local file, err = io.open(absPath, "w")
        if not file then
            return false, tostring(err)
        end
        file:write(content)
        file:close()
        return true, relPath
    end

    love.filesystem.createDirectory("maps")
    local ok, err = love.filesystem.write(relPath, content)
    if not ok then
        return false, tostring(err)
    end
    return true, relPath
end

---Serialize authoritative map data to deterministic Lua source (`return { ... }`).
---@return string
function MapData:serialize()
    return serialize.lua(self:toTable(), PREFERRED_KEY_ORDER)
end

---Return true if two `MapData` instances have identical cell interval occupancy and terrain paint.
---@param other MapData
---@return boolean equal
---@return string? reason
function MapData:hasSameOccupancy(other)
    if self.width ~= other.width or self.height ~= other.height then
        return false, "map dimensions differ"
    end

    for r = 1, self.height do
        for c = 1, self.width do
            local aLayers = self.matrix[r][c].layers
            local bLayers = other.matrix[r][c].layers
            if #aLayers ~= #bLayers then
                return false, string.format("layer count mismatch at (%d, %d)", c, r)
            end
            for i = 1, #aLayers do
                local a, b = aLayers[i], bLayers[i]
                if a.bottom ~= b.bottom or a.top ~= b.top or a.type ~= b.type or a.variant ~= b.variant then
                    return false, string.format("layer %d mismatch at (%d, %d)", i, c, r)
                end
            end
        end
    end

    local maxZ = math.max(self.maxApex, other.maxApex)
    for z in pairs(self.terrain) do
        if z > maxZ then
            maxZ = z
        end
    end
    for z in pairs(other.terrain) do
        if z > maxZ then
            maxZ = z
        end
    end
    for z = 0, maxZ do
        for li = 1, #MapData.TERRAIN_LAYERS do
            local layer = MapData.TERRAIN_LAYERS[li]
            for vy = 1, self.height + 1 do
                for vx = 1, self.width + 1 do
                    local aType = self:getTerrainVertex(vx, vy, z, layer)
                    local bType = other:getTerrainVertex(vx, vy, z, layer)
                    if aType ~= bType then
                        return false, string.format("terrain mismatch at (%d, %d, z=%d, %s)", vx, vy, z, layer)
                    end
                end
            end
        end
    end

    return true, nil
end

---Construct a `MapData` from a raw `MapDef` table.
---@param def MapDef
---@param name? string Optional map stem name.
---@return MapData
function MapData.new(def, name)
    assert(type(def) == "table", "MapData.new requires a map table")
    assert(def.version == 1, "Unsupported MapData version: " .. tostring(def.version))
    assert(type(def.width) == "number" and def.width >= 1, "MapData requires width >= 1")
    assert(type(def.height) == "number" and def.height >= 1, "MapData requires height >= 1")

    local self = setmetatable({}, MapData)
    self.version = def.version
    self.name = name or ""
    self.width = def.width
    self.height = def.height
    self.tileWidth = def.tileWidth or DEFAULT_TILE_SIZE
    self.tileHeight = def.tileHeight or DEFAULT_TILE_SIZE
    self.groundBlock = def.groundBlock or "sod"
    self.properties = def.properties and deepCopyPlain(def.properties) or {}
    self.maxApex = 0

    local defaultSpawn = def.defaultSpawn
        or {
            x = (self.width * self.tileWidth) / 2,
            y = (self.height * self.tileHeight) / 2,
            apex = 0,
        }
    self.defaultSpawn = {
        x = defaultSpawn.x,
        y = defaultSpawn.y,
        apex = defaultSpawn.apex or 0,
    }

    -- Pre-allocate dense 1-based [row][col] cell matrix within explicit map bounds.
    self.matrix = {}
    for r = 1, self.height do
        local row = {}
        for c = 1, self.width do
            row[c] = { apex = 0, layers = {} }
        end
        self.matrix[r] = row
    end

    if def.blocks then
        for i = 1, #def.blocks do
            self:addBlock(def.blocks[i])
        end
    end

    self.terrain = {}
    if def.terrain then
        for i = 1, #def.terrain do
            self:addTerrainRect(def.terrain[i])
        end
    end

    self.layers = copyLayersSection(def.layers)
    self.stickers = copyRecordList(def.stickers, copyStickerRecord)
    self.spawns = copySpawnsSection(def.spawns)

    return self
end

---Load a raw map Lua file from `maps/<mapName>.lua`.
---@param mapName string
---@return table rawTable
function MapData.loadRaw(mapName)
    local path = "maps/" .. mapName .. ".lua"
    local chunk, err = love.filesystem.load(path)
    assert(chunk, "Failed to load map '" .. path .. "': " .. tostring(err))
    local raw = chunk()
    assert(type(raw) == "table", "Map file did not return a table: " .. path)
    return raw
end

---Load a custom map file into a `MapData` instance.
---@param mapName string
---@return MapData
function MapData.load(mapName)
    return MapData.new(MapData.loadRaw(mapName), mapName)
end

return MapData
