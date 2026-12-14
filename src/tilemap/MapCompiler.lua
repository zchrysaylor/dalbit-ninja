---Two-pass deterministic compiler for custom tilemaps.
---Pass 1 (`mapGeometry.compile`): pure spatial geometry (clusters, colliders, column runs, surface IDs, wall faces)
---with zero `TileAtlas` or `love.graphics` dependency.
---Pass 2 (`mapTileBuilder.build`): visual tile records (cap groups, caps, walls, terrain, flat layers, stickers).

local mapGeometry = require("src.tilemap.mapGeometry")
local mapTileBuilder = require("src.tilemap.mapTileBuilder")
local terrainTiles = require("src.tilemap.terrainTiles")

---@class CompiledMap : CompiledGeometry
---@field topOverhangPx number Pixels the tallest elevated tile projects above `y = 0` (>= 0).
---@field clusterCapGroup table<integer, integer> Map of `clusterId -> capGroupId`.
---@field capBackingByCell table<integer, table<integer, table<integer, CompiledTileRecord>>> `[row][col][apex] = capBacking` underlay record.
---@field flatGroundTiles CompiledTileRecord[]
---@field elevatedTiles CompiledTileRecord[]
---@field overheadTiles CompiledTileRecord[]
---@field flatGroundTerrain CompiledTileRecord[]
---@field flatGroundStickers CompiledTileRecord[]
---@field elevatedTerrain CompiledTileRecord[]
---@field elevatedStickers CompiledTileRecord[]

---@class mapCompiler
local mapCompiler = {}

---Rebuild only terrain or sticker overlays on an existing `CompiledMap`.
---@param map MapData
---@param compiled CompiledMap
---@param tool "terrain"|"sticker"
---@return nil
function mapCompiler.refreshOverlay(map, compiled, tool)
    if tool == "terrain" then
        terrainTiles.build(map, compiled)
    else
        mapTileBuilder.buildStickers(map, compiled)
    end
end

---Build a fresh map. Paint and decals can later be refreshed independently.
---@param mapData MapData
---@return CompiledMap
function mapCompiler.compile(mapData)
    local compiled = mapGeometry.compile(mapData) --[[@as CompiledMap]]
    mapTileBuilder.build(mapData, compiled)
    terrainTiles.build(mapData, compiled)
    mapTileBuilder.buildStickers(mapData, compiled)
    return compiled
end

return mapCompiler
