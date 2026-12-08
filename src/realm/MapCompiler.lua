---Two-pass deterministic compiler for custom tilemaps.
---Pass 1 (`mapGeometry.compile`): pure spatial geometry (clusters, colliders, column runs, surface IDs, wall faces)
---with zero `TileAtlas` or `love.graphics` dependency.
---Pass 2 (`mapTileBuilder.build`): visual tile records (cap groups, caps, walls, terrain, flat layers, stickers).

local mapGeometry = require("src.realm.mapGeometry")
local mapTileBuilder = require("src.realm.mapTileBuilder")
local tileRules = require("src.realm.tileRules")

---@class CompiledMap : CompiledGeometry, CompiledTileOutput

---@class mapCompiler
local mapCompiler = {}

---Run only the pure spatial geometry pass (clusters, colliders, column runs, surface IDs, wall faces).
---Requires no loaded art or `love.graphics`.
---@param mapData MapData
---@return CompiledGeometry
function mapCompiler.compileGeometry(mapData)
    return mapGeometry.compile(mapData)
end

---Run only the visual tile pass against already-compiled geometry.
---@param mapData MapData
---@param geometry CompiledGeometry
---@return CompiledTileOutput
function mapCompiler.compileTiles(mapData, geometry)
    return mapTileBuilder.build(mapData, geometry)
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
    return mapTileBuilder.resolveTerrainReceiver(
        mapData,
        compiled.surfaceClusterIds,
        compiled.capBackingByCell,
        col,
        row,
        z
    ) ~= nil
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
---@param mask integer 1..15
---@param tilesetId string
---@return string[] tileIds
function mapCompiler.classifyTerrainMask(mask, tilesetId)
    return tileRules.classifyTerrainMask(mask, tilesetId)
end

---Compile `mapData` through both geometry and tile passes into a unified `CompiledMap`.
---@param mapData MapData
---@return CompiledMap
function mapCompiler.compile(mapData)
    local geometry = mapGeometry.compile(mapData)
    local tiles = mapTileBuilder.build(mapData, geometry)

    return {
        width = geometry.width,
        height = geometry.height,
        tileWidth = geometry.tileWidth,
        tileHeight = geometry.tileHeight,
        maxApex = geometry.maxApex,
        clusters = geometry.clusters,
        surfaceClusterIds = geometry.surfaceClusterIds,
        colliders = geometry.colliders,
        columnRuns = geometry.columnRuns,
        wallFaces = geometry.wallFaces,
        southFacesByCluster = geometry.southFacesByCluster,
        topOverhangPx = tiles.topOverhangPx,
        clusterCapGroup = tiles.clusterCapGroup,
        capBackingByCell = tiles.capBackingByCell,
        flatGroundTiles = tiles.flatGroundTiles,
        flatGroundTerrain = tiles.flatGroundTerrain,
        flatGroundStickers = tiles.flatGroundStickers,
        elevatedTiles = tiles.elevatedTiles,
        elevatedTerrain = tiles.elevatedTerrain,
        elevatedStickers = tiles.elevatedStickers,
        overheadTiles = tiles.overheadTiles,
    }
end

return mapCompiler
