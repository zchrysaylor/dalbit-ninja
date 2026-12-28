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

---@alias SpawnFacing "up"|"down"|"left"|"right"

---@class SpawnMarkerSpec
---@field id string Named spawn key (e.g. `"from_tent"`), unique within the map.
---@field x number Ground-plane X position in pixels.
---@field y number Ground-plane Y position in pixels.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.
---@field facing? SpawnFacing Initial facing direction.

---@class StickerSpec
---@field sprite string Sticker ID in `TileAtlas`.
---@field x number Ground-plane X position in pixels.
---@field y number Ground-plane Y position in pixels.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.
---@field uid? string Stable instance ID, unique within the map.
---@field props? table<string, any> Plain per-instance data.
---@field trigger? string Optional trigger gate name.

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
---@field trigger? string Optional trigger gate name.

---@class WarpSpawnSpec
---@field id? string Warp destination key in `MapTransitions` (legacy fallback).
---@field x number Top-left X in pixels.
---@field y number Top-left Y in pixels.
---@field width number Trigger width in pixels.
---@field height number Trigger height in pixels.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.
---@field uid? string Stable instance ID, unique within the map.
---@field props? table<string, any> Plain per-instance data.
---@field trigger? string Optional trigger gate name.
---@field destMap? string Direct target map stem.
---@field destSpawnId? string Named spawn point on `destMap`.
---@field destX? number Direct destination X in pixels.
---@field destY? number Direct destination Y in pixels.
---@field destApex? integer Direct destination surface height in `TILE_Z` steps.
---@field facing? SpawnFacing Direct arrival facing direction.

---@class BarrierSpawnSpec
---@field x number Top-left X in pixels.
---@field y number Top-left Y in pixels.
---@field width number Barrier width in pixels.
---@field height number Barrier height in pixels.

---@class SensorCellRect
---@field x integer 1-based start column.
---@field y integer 1-based start row.
---@field xSpan? integer Footprint width in cells. Defaults to 1.
---@field ySpan? integer Footprint height in cells. Defaults to 1.

---@class SensorSpec
---@field uid? string Stable instance ID, unique within the map.
---@field trigger string Trigger name fired on entry.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.
---@field cells SensorCellRect[] Non-empty cell rectangles inside the map bounds.

---@class MarkerSpec
---@field uid? string Stable instance ID, unique within the map.
---@field type "callout" Callout marker kind.
---@field x number Ground-plane X in pixels.
---@field y number Ground-plane Y in pixels.
---@field apex? integer Supporting surface height in `TILE_Z` steps. Defaults to 0.
---@field text string Callout text.
---@field startRadius? number Radius in pixels where the callout begins to show.
---@field exitRadius? number Radius in pixels where the callout fully exits.
---@field wrapWidth? number Text wrap width in pixels.
---@field permanent? boolean Whether the callout is dismissed permanently after its first activation.
---@field trigger? string Optional trigger gate name.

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
---@field spawnPoints? SpawnMarkerSpec[] Named player spawn markers.
---@field sensors? SensorSpec[] Authored trigger field sensors.
---@field markers? MarkerSpec[] Authored callout markers.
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
---@field spawnPoints SpawnMarkerSpec[] Named player spawn markers.
---@field sensors SensorSpec[] Authored trigger field sensors.
---@field markers MarkerSpec[] Authored callout markers.
---@field uidCounters table<string, integer> Per-kind monotonic high-water marks for generated UIDs.
local MapData = {}
MapData.__index = MapData

local DEFAULT_TILE_SIZE = 16
local UID_KINDS = { "husk", "soul", "sticker", "warp", "sensor", "marker" }
local VALID_FACINGS = { up = true, down = true, left = true, right = true }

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
    spawnPoints = 14,
    sensors = 15,
    markers = 16,
    uidCounters = 17,
    id = 18,
    uid = 19,
    sprite = 20,
    type = 21,
    variant = 22,
    layer = 23,
    tileset = 24,
    tile = 25,
    col = 26,
    row = 27,
    vx = 28,
    vy = 29,
    vxSpan = 30,
    vySpan = 31,
    x = 32,
    y = 33,
    xSpan = 34,
    ySpan = 35,
    z = 36,
    zSpan = 37,
    apex = 38,
    props = 39,
    ground = 40,
    overhead = 41,
    husks = 42,
    souls = 43,
    warps = 44,
    barriers = 45,
    trigger = 46,
    destMap = 47,
    destSpawnId = 48,
    destX = 49,
    destY = 50,
    destApex = 51,
    facing = 52,
    cells = 53,
    text = 54,
    startRadius = 55,
    exitRadius = 56,
    wrapWidth = 57,
    permanent = 58,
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

---Return true when `value` is a non-negative integer.
---@param value any
---@return boolean
local function isNonNegativeInteger(value)
    return Util.isFiniteNumber(value) and value >= 0 and value == math.floor(value)
end

---Return true when `value` is a positive integer (`>= 1`).
---@param value any
---@return boolean
local function isPositiveInteger(value)
    return Util.isFiniteNumber(value) and value >= 1 and value == math.floor(value)
end

---Return true when `id` is a valid flat trigger identifier (matches `Triggers.validId`).
---@param id any
---@return boolean
local function isValidTriggerId(id)
    return type(id) == "string" and id:match("^[%w_%-%.]+$") ~= nil
end

---Return true when `expr` is a valid flat trigger condition (`"id"` or `"!id"`).
---@param expr any
---@return boolean
local function isValidTriggerExpr(expr)
    if type(expr) ~= "string" then
        return false
    end
    local id = expr:sub(1, 1) == "!" and expr:sub(2) or expr
    return isValidTriggerId(id)
end

---Return true when `(x, y)` lies inside this map's half-open pixel bounds.
---@param x number
---@param y number
---@return boolean
function MapData:inPixelBounds(x, y)
    local mapW, mapH = self:getPixelDimensions()
    return Util.isFiniteNumber(x) and Util.isFiniteNumber(y) and x >= 0 and x < mapW and y >= 0 and y < mapH
end

---Normalize and copy a single `SpawnMarkerSpec` record.
---@param s SpawnMarkerSpec
---@return SpawnMarkerSpec
local function copySpawnMarkerRecord(s)
    return {
        id = s.id,
        x = s.x,
        y = s.y,
        apex = s.apex or 0,
        facing = s.facing,
    }
end

---Validate a `SpawnMarkerSpec` against map bounds and optional existing ids.
---@param map MapData
---@param spec SpawnMarkerSpec
---@param seenIds? table<string, boolean>
---@param context string
---@return nil
local function validateSpawnMarker(map, spec, seenIds, context)
    assert(type(spec) == "table", context .. " must be a table")
    assert(
        type(spec.id) == "string" and spec.id ~= "" and spec.id:match("^[%w_%-]+$") ~= nil,
        context .. " id must be a non-empty [A-Za-z0-9_-] string"
    )
    assert(not (seenIds and seenIds[spec.id]), string.format("Duplicate spawn point id '%s'", spec.id))
    if seenIds then
        seenIds[spec.id] = true
    end
    assert(map:inPixelBounds(spec.x, spec.y), string.format("%s '%s' is outside map pixel bounds", context, spec.id))
    if spec.apex ~= nil then
        assert(
            isNonNegativeInteger(spec.apex),
            string.format("%s '%s' apex must be a non-negative integer", context, spec.id)
        )
    end
    if spec.facing ~= nil then
        assert(
            VALID_FACINGS[spec.facing] == true,
            string.format("%s '%s' has invalid facing '%s'", context, spec.id, tostring(spec.facing))
        )
    end
end

---Copy a single `SensorCellRect` record.
---@param cell SensorCellRect
---@return SensorCellRect
local function copySensorCell(cell)
    return {
        x = cell.x,
        y = cell.y,
        xSpan = cell.xSpan,
        ySpan = cell.ySpan,
    }
end

---Normalize and copy a single `SensorSpec` record.
---@param s SensorSpec
---@return SensorSpec
local function copySensorRecord(s)
    local cells = {}
    for i = 1, #s.cells do
        cells[i] = copySensorCell(s.cells[i])
    end
    return {
        uid = s.uid,
        trigger = s.trigger,
        apex = s.apex,
        cells = cells,
    }
end

---Validate a `SensorSpec` trigger and in-bounds cell rectangles.
---@param map MapData
---@param spec SensorSpec
---@param context string
---@return nil
local function validateSensor(map, spec, context)
    assert(type(spec) == "table", context .. " must be a table")
    assert(isValidTriggerId(spec.trigger), context .. " trigger must be a valid trigger id")
    if spec.apex ~= nil then
        assert(isNonNegativeInteger(spec.apex), context .. " apex must be a non-negative integer")
    end
    assert(type(spec.cells) == "table" and #spec.cells > 0, context .. " cells must be a non-empty array")
    for i = 1, #spec.cells do
        local cell = spec.cells[i]
        local cellCtx = string.format("%s cell#%d", context, i)
        assert(type(cell) == "table", cellCtx .. " must be a table")
        assert(isPositiveInteger(cell.x), cellCtx .. " x must be a positive integer")
        assert(isPositiveInteger(cell.y), cellCtx .. " y must be a positive integer")
        local xSpan = cell.xSpan == nil and 1 or cell.xSpan
        local ySpan = cell.ySpan == nil and 1 or cell.ySpan
        assert(isPositiveInteger(xSpan), cellCtx .. " xSpan must be a positive integer")
        assert(isPositiveInteger(ySpan), cellCtx .. " ySpan must be a positive integer")
        assert(
            map:inBounds(cell.x, cell.y) and map:inBounds(cell.x + xSpan - 1, cell.y + ySpan - 1),
            cellCtx .. " is outside map bounds"
        )
    end
end

---Normalize and copy a single `MarkerSpec` record.
---@param s MarkerSpec
---@return MarkerSpec
local function copyMarkerRecord(s)
    return {
        uid = s.uid,
        type = s.type,
        x = s.x,
        y = s.y,
        apex = s.apex,
        text = s.text,
        startRadius = s.startRadius,
        exitRadius = s.exitRadius,
        wrapWidth = s.wrapWidth,
        permanent = s.permanent,
        trigger = s.trigger,
    }
end

local DEFAULT_CALLOUT_START_RADIUS = 32
local MIN_CALLOUT_HYSTERESIS = 4

---Validate a `MarkerSpec` radii, apex, and optional trigger gate.
---@param spec MarkerSpec
---@param context string
---@return nil
local function validateMarker(spec, context)
    assert(type(spec) == "table", context .. " must be a table")
    assert(spec.type == "callout", context .. " type must be 'callout'")
    assert(Util.isFiniteNumber(spec.x) and Util.isFiniteNumber(spec.y), context .. " requires finite numeric x and y")
    if spec.apex ~= nil then
        assert(isNonNegativeInteger(spec.apex), context .. " apex must be a non-negative integer")
    end
    assert(type(spec.text) == "string" and spec.text ~= "", context .. " text must be a non-empty string")
    local startRadius = spec.startRadius == nil and DEFAULT_CALLOUT_START_RADIUS or spec.startRadius
    if spec.startRadius ~= nil then
        assert(
            Util.isFiniteNumber(startRadius) and startRadius >= 0,
            context .. " startRadius must be a non-negative number"
        )
    end
    if spec.exitRadius ~= nil then
        assert(
            Util.isFiniteNumber(spec.exitRadius) and spec.exitRadius >= 0,
            context .. " exitRadius must be a non-negative number"
        )
        assert(
            spec.exitRadius >= startRadius + MIN_CALLOUT_HYSTERESIS,
            context .. " exitRadius must be >= startRadius + " .. MIN_CALLOUT_HYSTERESIS
        )
    end
    if spec.wrapWidth ~= nil then
        assert(Util.isFiniteNumber(spec.wrapWidth) and spec.wrapWidth > 0, context .. " wrapWidth must be positive")
    end
    if spec.permanent ~= nil then
        assert(type(spec.permanent) == "boolean", context .. " permanent must be a boolean")
    end
    if spec.trigger ~= nil then
        assert(isValidTriggerExpr(spec.trigger), context .. " trigger must be a valid trigger condition")
    end
end

---Validate an optional trigger condition on a spawn, sticker, or warp record.
---@param record table
---@param context string
---@return nil
local function validateOptionalTrigger(record, context)
    if record.trigger ~= nil then
        assert(isValidTriggerExpr(record.trigger), context .. " trigger must be a valid trigger condition")
    end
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
        trigger = s.trigger,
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

---Look up a named spawn marker by id, or return nil when absent.
---@param spawnId string
---@return SpawnMarkerSpec?
function MapData:getSpawnPoint(spawnId)
    for i = 1, #self.spawnPoints do
        if self.spawnPoints[i].id == spawnId then
            return self.spawnPoints[i]
        end
    end
    return nil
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
    if #self.spawnPoints > 0 then
        out.spawnPoints = copyRecordList(self.spawnPoints, copySpawnMarkerRecord)
    end
    if #self.sensors > 0 then
        out.sensors = copyRecordList(self.sensors, copySensorRecord)
    end
    if #self.markers > 0 then
        out.markers = copyRecordList(self.markers, copyMarkerRecord)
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
    for _, list in ipairs({
        self.stickers,
        self.spawns.husks,
        self.spawns.souls,
        self.spawns.warps,
        self.sensors,
        self.markers,
    }) do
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
---@param kind "husk"|"soul"|"sticker"|"warp"|"sensor"|"marker"
---@return string
function MapData:nextUid(kind)
    local nextId = math.max(self.uidCounters[kind] or 0, highestExistingUid(self, kind)) + 1
    self.uidCounters[kind] = nextId
    return self.name .. "_" .. kind .. "_" .. nextId
end

---Return `record` with a `uid`, falling back to a deterministic `<map>.<id|sprite>.<x>.<y>` on a copy,
---with `.<apex>` appended for raised records so vertically stacked ones stay distinct.
---The fallback is never written back, so it changes if the record is moved.
---@generic T : SpawnPointSpec|WarpSpawnSpec|StickerSpec|MarkerSpec
---@param record T
---@return T
function MapData:withUid(record)
    if record.uid and record.uid ~= "" then
        return record
    end
    local copy = Util.shallowCopy(record)
    copy.uid = table.concat(
        { self.name, record.id or record.sprite or record.destMap or record.type or "item", record.x, record.y },
        "."
    )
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
    validateOptionalTrigger(spec, "Sticker")
    local record = copyStickerRecord(spec)
    record.uid = record.uid or self:nextUid("sticker")
    self.stickers[#self.stickers + 1] = record
end

---Append a named spawn marker to `self.spawnPoints` after validating its id and bounds.
---@param spec SpawnMarkerSpec
---@return nil
function MapData:addSpawnPoint(spec)
    validateSpawnMarker(self, spec, nil, "Spawn point")
    assert(not self:getSpawnPoint(spec.id), string.format("Duplicate spawn point id '%s'", spec.id))
    self.spawnPoints[#self.spawnPoints + 1] = copySpawnMarkerRecord(spec)
end

---Append an authored sensor to `self.sensors`, generating a `uid` when omitted.
---@param spec SensorSpec
---@return nil
function MapData:addSensor(spec)
    validateSensor(self, spec, "Sensor")
    local record = copySensorRecord(spec)
    record.uid = record.uid or self:nextUid("sensor")
    self.sensors[#self.sensors + 1] = record
end

---Append an authored marker to `self.markers`, generating a `uid` when omitted.
---@param spec MarkerSpec
---@return nil
function MapData:addMarker(spec)
    validateMarker(spec, "Marker")
    local record = copyMarkerRecord(spec)
    record.uid = record.uid or self:nextUid("marker")
    self.markers[#self.markers + 1] = record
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

---Remove the closest named spawn marker at `apex` within `radius` pixels of `(x, y)`.
---@param x number
---@param y number
---@param apex integer
---@param radius number
---@return boolean removed
function MapData:removeSpawnPointNear(x, y, apex, radius)
    return removeNearest(self.spawnPoints, x, y, apex, radius)
end

---Append an authored spawn record (`"husks"` or `"souls"`) to `self.spawns`, generating a `uid` when omitted.
---@param kind "husks"|"souls"
---@param spec SpawnPointSpec
---@return nil
function MapData:addSpawn(kind, spec)
    validateOptionalTrigger(spec, "Spawn " .. kind)
    local list = self.spawns[kind]
    list[#list + 1] = {
        id = spec.id,
        uid = spec.uid or self:nextUid(kind == "husks" and "husk" or "soul"),
        x = spec.x,
        y = spec.y,
        apex = spec.apex or 0,
        props = copyProps(spec.props, getDefaultProps(kind, spec.id)),
        trigger = spec.trigger,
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
    for i, sticker in ipairs(self.stickers) do
        validateOptionalTrigger(sticker, string.format("Sticker #%d", i))
    end
    self.spawns = copySpawnsSection(def.spawns)
    for _, kind in ipairs({ "husks", "souls", "warps" }) do
        for i, record in ipairs(self.spawns[kind]) do
            validateOptionalTrigger(record, string.format("Spawn %s #%d", kind, i))
        end
    end
    self.spawnPoints = {}
    local seenSpawnIds = {}
    for i, spec in ipairs(def.spawnPoints or {}) do
        local context = string.format("Spawn point #%d", i)
        validateSpawnMarker(self, spec, seenSpawnIds, context)
        self.spawnPoints[i] = copySpawnMarkerRecord(spec)
    end
    self.sensors = {}
    for i, spec in ipairs(def.sensors or {}) do
        validateSensor(self, spec, string.format("Sensor #%d", i))
        self.sensors[i] = copySensorRecord(spec)
    end
    self.markers = {}
    for i, spec in ipairs(def.markers or {}) do
        validateMarker(spec, string.format("Marker #%d", i))
        self.markers[i] = copyMarkerRecord(spec)
    end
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
