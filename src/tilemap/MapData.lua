---Authoritative in-memory and serializable representation of a custom tilemap room.
---Stores height-interval blocks in a fixed-bounds cell matrix, dual-grid vertex terrain paint,
---optional flat height-0/overhead layers, stickers, authored spawn records, and room properties.
---Pure saved/authored state only: compiled geometry and runtime platforms live in `MapQuery`.

local grid = require("src.tilemap.grid")
local terrain = require("src.tilemap.terrain")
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
---@field floorTile? boolean An explicit height-zero tile exists here.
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
---@field uid? string Stable instance ID, unique within the map.
---@field props? table<string, any> Plain per-instance data.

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
---@field uid? string Stable instance ID, unique within the map.
---@field props? table<string, any> Plain per-instance data overriding the scantling's default `props`.

---@class WarpSpawnSpec
---@field id string Warp destination key in `MapTransitions`.
---@field x number Top-left X in pixels.
---@field y number Top-left Y in pixels.
---@field width number Trigger width in pixels.
---@field height number Trigger height in pixels.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.
---@field uid? string Stable instance ID, unique within the map.
---@field props? table<string, any> Plain per-instance data.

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
---@field uidCounters? table<string, integer> Per-kind monotonic high-water marks for generated UIDs.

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
---@field uidCounters table<string, integer> Per-kind monotonic high-water marks for generated UIDs.
local MapData = {}
MapData.__index = MapData

local DEFAULT_TILE_SIZE = 16
local UID_KINDS = { "husk", "soul", "sticker", "warp" }

---@type (fun(kind: "husks"|"souls", id: string): table?)?
local defaultPropsLookup = nil

---Register the callback used to fetch default scantling `props` for spawn records.
---Decouples `MapData` from vessel registries.
---@param fn (fun(kind: "husks"|"souls", id: string): table?)?
---@return nil
function MapData.setDefaultPropsLookup(fn)
    defaultPropsLookup = fn
end

---@param kind "husks"|"souls"
---@param id string
---@return table<string, any>?
local function getDefaultProps(kind, id)
    return defaultPropsLookup and defaultPropsLookup(kind, id) or nil
end

MapData.TERRAIN_LAYERS = terrain.LAYERS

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
    uidCounters = 14,
    id = 15,
    uid = 16,
    sprite = 17,
    type = 18,
    variant = 19,
    layer = 20,
    tileset = 21,
    tile = 22,
    col = 23,
    row = 24,
    vx = 25,
    vy = 26,
    vxSpan = 27,
    vySpan = 28,
    x = 29,
    y = 30,
    xSpan = 31,
    ySpan = 32,
    z = 33,
    zSpan = 34,
    apex = 35,
    props = 36,
    ground = 37,
    overhead = 38,
    husks = 39,
    souls = 40,
    warps = 41,
    barriers = 42,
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

---Copy instance `props`, dropping values equal to `defaults`. Returns nil when nothing remains.
---@param props? table<string, any>
---@param defaults? table<string, any>
---@return table<string, any>?
local function copyProps(props, defaults)
    if not props then
        return nil
    end
    local out = nil
    for k, v in pairs(props) do
        local default = defaults and defaults[k]
        if default == nil or serialize.lua(v) ~= serialize.lua(default) then
            out = out or {}
            out[k] = Util.deepCopy(v)
        end
    end
    return out
end

---Normalize and copy a single `StickerSpec` record.
---@param s StickerSpec
---@return StickerSpec
local function copyStickerRecord(s)
    return {
        uid = s.uid,
        sprite = s.sprite,
        x = s.x,
        y = s.y,
        apex = s.apex or 0,
        props = copyProps(s.props),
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

---Copy spawn records, omitting `props` that match the scantling defaults from `defaultPropsLookup`.
---@generic T : table
---@param list? T[]
---@param kind? "husks"|"souls"
---@return T[]
local function copySpawnRecords(list, kind)
    return copyRecordList(list, function(record)
        local copy = Util.shallowCopy(record)
        local defaults = kind and getDefaultProps(kind, record.id) or nil
        copy.props = copyProps(record.props, defaults)
        return copy
    end)
end

---Copy a `spawns` section (`husks`, `souls`, `warps`, `barriers`) into fresh tables.
---@param spawns? MapSpawns|MapSpawnsDef
---@return MapSpawns
local function copySpawnsSection(spawns)
    local src = spawns or {}
    return {
        husks = copySpawnRecords(src.husks, "husks"),
        souls = copySpawnRecords(src.souls, "souls"),
        warps = copySpawnRecords(src.warps),
        barriers = copyRecordList(src.barriers),
    }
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

---Return whether `(col, row)` has a walkable ground floor (outdoor fill or authored floor tile).
---@param col integer
---@param row integer
---@return boolean
function MapData:hasGround(col, row)
    local cell = self:getCell(col, row)
    return cell ~= nil and (self.groundBlock ~= "none" or cell.floorTile == true)
end

---Return the terrain material painted at vertex `(vx, vy, z)` on `layer`, or nil.
---@param vx integer
---@param vy integer
---@param z? integer
---@param layer? string
---@return string?
function MapData:getTerrainVertex(vx, vy, z, layer)
    return terrain.get(self.terrain, vx, vy, z or 0, layer or "floor")
end

---Set or erase the terrain material at vertex `(vx, vy, z)` on `layer`.
---@param vx integer
---@param vy integer
---@param z integer
---@param layer string
---@param value string?
---@return boolean changed
function MapData:setTerrainVertex(vx, vy, z, layer, value)
    assert(self:inVertexBounds(vx, vy), "Terrain vertex outside map")
    return terrain.set(self.terrain, vx, vy, z, layer, value)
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
        local rects = grid.packRectangles(bucket.lookup)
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
        terrain = terrain.pack(self.terrain),
        layers = copyLayersSection(self.layers),
        stickers = copyRecordList(self.stickers, copyStickerRecord),
        spawns = copySpawnsSection(self.spawns),
    }

    if next(self.properties) ~= nil then
        out.properties = Util.deepCopy(self.properties)
    end
    if next(self.uidCounters) ~= nil then
        out.uidCounters = Util.shallowCopy(self.uidCounters)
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

---Return the highest numeric counter currently used by `<map>_<kind>_<N>` across all UID-bearing lists.
---@param self MapData
---@param kind string
---@return integer
local function highestExistingUid(self, kind)
    local prefix = self.name .. "_" .. kind .. "_"
    local highest = 0
    for _, list in ipairs({ self.stickers, self.spawns.husks, self.spawns.souls, self.spawns.warps }) do
        for _, record in ipairs(list) do
            local uid = record.uid
            if uid and uid:sub(1, #prefix) == prefix then
                local counter = uid:sub(#prefix + 1):match("^%d+$")
                if counter then
                    highest = math.max(highest, tonumber(counter) or 0)
                end
            end
        end
    end
    return highest
end

---Merge serialized `uidCounters` with the highest existing `<map>_<kind>_<N>` per kind.
---@param self MapData
---@param defCounters? table<string, integer>
---@return table<string, integer>
local function initUidCounters(self, defCounters)
    local counters = {}
    if defCounters then
        for kind, count in pairs(defCounters) do
            if type(kind) == "string" and type(count) == "number" and count > 0 then
                counters[kind] = count
            end
        end
    end
    for _, kind in ipairs(UID_KINDS) do
        local highest = highestExistingUid(self, kind)
        if highest > (counters[kind] or 0) then
            counters[kind] = highest
        end
    end
    return counters
end

---Return a monotonically increasing `<map>_<kind>_<counter>` instance ID.
---Advances `self.uidCounters[kind]` so deleted high-water IDs are never reused.
---@param kind "husk"|"soul"|"sticker"|"warp"
---@return string
function MapData:nextUid(kind)
    local nextId = math.max(self.uidCounters[kind] or 0, highestExistingUid(self, kind)) + 1
    self.uidCounters[kind] = nextId
    return self.name .. "_" .. kind .. "_" .. nextId
end

---Return `record` with a `uid`, falling back to a deterministic `<map>.<id|sprite>.<x>.<y>` on a copy,
---with `.<apex>` appended for raised records so vertically stacked ones stay distinct.
---The fallback is never written back, so it changes if the record is moved.
---@generic T : SpawnPointSpec|WarpSpawnSpec|StickerSpec
---@param record T
---@return T
function MapData:withUid(record)
    if record.uid then
        return record
    end
    local copy = Util.shallowCopy(record)
    copy.uid = table.concat({ self.name, record.id or record.sprite, record.x, record.y }, ".")
    local apex = record.apex or 0
    if apex ~= 0 then
        copy.uid = copy.uid .. "." .. apex
    end
    return copy
end

---Append an authored sticker record to `self.stickers`, generating a `uid` when omitted.
---@param spec StickerSpec
---@return nil
function MapData:addSticker(spec)
    local record = copyStickerRecord(spec)
    record.uid = record.uid or self:nextUid("sticker")
    self.stickers[#self.stickers + 1] = record
end

local function removeNearest(list, x, y, apex, radius)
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

---Remove the closest sticker at `apex` within `radius` pixels of `(x, y)`.
---@param x number
---@param y number
---@param apex integer
---@param radius number
---@return boolean removed
function MapData:removeStickerNear(x, y, apex, radius)
    return removeNearest(self.stickers, x, y, apex, radius)
end

---Append an authored spawn record (`"husks"` or `"souls"`) to `self.spawns`, generating a `uid` when omitted.
---@param kind "husks"|"souls"
---@param spec SpawnPointSpec
---@return nil
function MapData:addSpawn(kind, spec)
    local list = self.spawns[kind]
    list[#list + 1] = {
        id = spec.id,
        uid = spec.uid or self:nextUid(kind == "husks" and "husk" or "soul"),
        x = spec.x,
        y = spec.y,
        apex = spec.apex or 0,
        props = copyProps(spec.props, getDefaultProps(kind, spec.id)),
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
    return removeNearest(self.spawns[kind], x, y, apex, radius)
end

---Write deterministic Lua source to `maps/<mapName>.lua` (in the workspace for source runs, or LÖVE save dir when packaged).
---Returns `true, relPath` on success or `false, err` if validation or writing fails.
---@param mapName? string Defaults to `self.name`.
---@return boolean ok
---@return string pathOrErr
function MapData:save(mapName)
    local targetName = mapName or self.name
    assert(targetName and targetName ~= "", "MapData:save requires a map name")
    local content = self:serialize()
    local relPath = "maps/" .. targetName .. ".lua"

    local parsed, parseErr = serialize.parse(content)
    if parseErr or type(parsed) ~= "table" then
        return false, tostring(parseErr or "Serialized map did not parse to a table")
    end

    local root = love.filesystem.getSource()
    if love.filesystem.isFused() or root:match("%.love$") then
        love.filesystem.createDirectory("maps")
        root = love.filesystem.getSaveDirectory()
    end
    local ok, err = Util.writeFileAtomic(root .. "/" .. relPath, content)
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

    if serialize.lua(self.terrain) ~= serialize.lua(other.terrain) then
        return false, "terrain differs"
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
    self.properties = def.properties and Util.deepCopy(def.properties) or {}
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
    local function inVertexBounds(vx, vy)
        return self:inVertexBounds(vx, vy)
    end
    for _, spec in ipairs(def.terrain or {}) do
        terrain.addRect(self.terrain, spec, inVertexBounds)
    end
    self.layers = copyLayersSection(def.layers)
    for _, tile in ipairs(self.layers.ground) do
        local cell = self:getCell(tile.col, tile.row)
        if cell then
            cell.floorTile = true
        end
    end
    self.stickers = copyRecordList(def.stickers, copyStickerRecord)
    self.spawns = copySpawnsSection(def.spawns)
    self.uidCounters = initUidCounters(self, def.uidCounters)

    return self
end

---Return whether a custom map file exists at `maps/<mapName>.lua`.
---@param mapName string
---@return boolean
function MapData.exists(mapName)
    return love.filesystem.getInfo("maps/" .. mapName .. ".lua") ~= nil
end

---Load and parse a raw map data file from `maps/<mapName>.lua` without executing Lua code.
---Raises via `assert` if the file cannot be read, fails to parse, or does not contain a table
---(unlike `MapData:save`, which returns `ok, pathOrErr`).
---@param mapName string
---@return MapDef rawTable
function MapData.loadRaw(mapName)
    local path = "maps/" .. mapName .. ".lua"
    local text, err = love.filesystem.read(path)
    assert(text, "Failed to read map '" .. path .. "': " .. tostring(err))
    local raw, parseErr = serialize.parse(text)
    assert(not parseErr, "Failed to parse map '" .. path .. "': " .. tostring(parseErr))
    assert(type(raw) == "table", "Map file did not return a table: " .. path)
    return raw
end

---Load a custom map file into a `MapData` instance.
---Raises via `assert` if reading, parsing, or validation fails (unlike `MapData:save`, which returns `ok, pathOrErr`).
---@param mapName string
---@return MapData
function MapData.load(mapName)
    return MapData.new(MapData.loadRaw(mapName), mapName)
end

return MapData
