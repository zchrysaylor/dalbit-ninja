local grid = require("src.tilemap.grid")
local terrain = require("src.tilemap.terrain")
local mapGeometry = require("src.tilemap.mapGeometry")
local tileRules = require("src.tilemap.tileRules")
local PRIORITY = require("src.tilemap.drawLayers").PRIORITY

local terrainTiles = {}

-- Hoisted dual-grid vertex-to-cell corner stamps (colOffset, rowOffset, cornerBit).
local TERRAIN_VERTEX_STAMPS = {
    { -1, -1, 1 }, -- SE
    { 0, -1, 2 }, -- SW
    { 0, 0, 4 }, -- NW
    { -1, 0, 8 }, -- NE
}

---Resolve what kind of terrain receiver exists at `(col, row, z)`.
---Shared by the terrain compiler, editor preview, and editor commit so all three agree exactly.
---@param mapData MapData
---@param compiled CompiledMap
---@param col integer
---@param row integer
---@param z integer
---@return "ground"|"backing"|"cap"|nil kind
---@return CompiledTileRecord|integer|nil receiver Backing record (`"backing"`) or cluster ID (`"cap"`).
function terrainTiles.receiver(mapData, compiled, col, row, z)
    if not mapData:inBounds(col, row) then
        return nil, nil
    end
    if z == 0 then
        if mapData:hasGround(col, row) then
            return "ground", nil
        end
        return nil, nil
    end
    local backing = grid.atHeight(compiled.capBackingByCell, col, row, z)
    if backing then
        return "backing", backing
    end
    local cid = grid.atHeight(compiled.surfaceClusterIds, col, row, z)
    if cid and not mapGeometry.isCoveredAbove(mapData, col, row, z) then
        return "cap", cid
    end
    return nil, nil
end

local function cornerMasks(map, vertices)
    local masks = {}
    for y, row in pairs(vertices) do
        for x in pairs(row) do
            for _, stamp in ipairs(TERRAIN_VERTEX_STAMPS) do
                local c, r = x + stamp[1], y + stamp[2]
                if map:inBounds(c, r) then
                    masks[r] = masks[r] or {}
                    masks[r][c] = (masks[r][c] or 0) + stamp[3]
                end
            end
        end
    end
    return masks
end

---@param map MapData
---@param compiled CompiledMap
function terrainTiles.build(map, compiled)
    local flat, elevated = {}, {}
    terrain.eachMaterial(map.terrain, function(z, layer, name, vertices)
        local tileset = TileAtlas.getTerrainTileset(name)
        local set = TileAtlas.getTileset(tileset)
        local elevation = Height.toPixels(z)
        local output = z == 0 and flat or elevated
        local masks = cornerMasks(map, vertices)

        local function emit(c, r, mask)
            local kind, receiver = terrainTiles.receiver(map, compiled, c, r, z)
            if not kind then
                return
            end
            local backing = kind == "backing" and receiver or nil
            local cluster = kind == "cap" and compiled.clusters[receiver] or nil
            local priority = backing and PRIORITY.TERRAIN_UNDERLAY or PRIORITY.TERRAIN
            for _, id in ipairs(tileRules.classifyTerrainMask(mask, tileset)) do
                local tile = {
                    x = (c - 1) * map.tileWidth,
                    y = (r - 1) * map.tileHeight - elevation,
                    width = set.tileWidth,
                    height = set.tileHeight,
                    sortY = r * map.tileHeight,
                    elevation = elevation,
                    base = 0,
                    apex = z,
                    layer = layer,
                    typePriority = priority[layer],
                    tileId = id,
                    tileset = tileset,
                }
                if backing then
                    tile.base = backing.base
                    tile.clusterId = backing.clusterId
                    tile.receiverClusterId = backing.receiverClusterId
                    tile.receiverCapGroupId = backing.receiverCapGroupId
                    tile.supportClusterIds = backing.supportClusterIds
                    tile.columnRun = backing.columnRun
                    tile.isCapUnderlay = true
                elseif cluster then
                    tile.base = Height.toPixels(cluster.base)
                    tile.clusterId = cluster.id
                    tile.supportClusterIds = cluster.supportClusterIds
                    tile.columnRun = cluster.columnRuns[r][c]
                end
                output[#output + 1] = tile
            end
        end

        for _, r in ipairs(grid.sortedKeys(masks)) do
            for _, c in ipairs(grid.sortedKeys(masks[r])) do
                emit(c, r, masks[r][c])
            end
        end
    end)
    compiled.flatGroundTerrain, compiled.elevatedTerrain = flat, elevated
end

return terrainTiles
