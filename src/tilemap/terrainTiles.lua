---Dual-grid terrain autotile compiler for ground, cap, and cap-backing surfaces.
local terrain = require("src.tilemap.terrain")
local tileRules = require("src.tilemap.tileRules")
local PRIORITY = require("src.tilemap.drawLayers").PRIORITY

---@class terrainTiles
local terrainTiles = {}

-- Hoisted dual-grid vertex-to-cell corner stamps (colOffset, rowOffset, cornerBit).
local TERRAIN_VERTEX_STAMPS = {
    { -1, -1, 1 }, -- SE
    { 0, -1, 2 }, -- SW
    { 0, 0, 4 }, -- NW
    { -1, 0, 8 }, -- NE
}

local function cornerMasks(map, vertices)
    local masks = {}
    for y, row in pairs(vertices) do
        for x in pairs(row) do
            for _, stamp in ipairs(TERRAIN_VERTEX_STAMPS) do
                local col = x + stamp[1]
                local rowIdx = y + stamp[2]
                if map:inBounds(col, rowIdx) then
                    masks[rowIdx] = masks[rowIdx] or {}
                    masks[rowIdx][col] = (masks[rowIdx][col] or 0) + stamp[3]
                end
            end
        end
    end
    return masks
end

---Compile painted dual-grid terrain vertices into flat and elevated tile records.
---@param map MapData
---@param compiled CompiledMap
---@return nil
function terrainTiles.build(map, compiled)
    local flat = {}
    local elevated = {}
    terrain.eachMaterial(map.terrain, function(z, layer, name, vertices)
        local tileset = TileAtlas.getTerrainTileset(name)
        local set = TileAtlas.getTileset(tileset)
        local elevation = Height.toPixels(z)
        local output = z == 0 and flat or elevated
        local masks = cornerMasks(map, vertices)

        local function emit(col, row, mask)
            local kind, receiver = terrain.receiver(map, compiled, col, row, z)
            if not kind then
                return
            end
            local backing = kind == "backing" and receiver or nil
            local cluster = kind == "cap" and compiled.clusters[receiver] or nil
            local priority = backing and PRIORITY.TERRAIN_UNDERLAY or PRIORITY.TERRAIN
            for _, id in ipairs(tileRules.classifyTerrainMask(mask, tileset)) do
                local tile = {
                    x = (col - 1) * map.tileWidth,
                    y = (row - 1) * map.tileHeight - elevation,
                    width = set.tileWidth,
                    height = set.tileHeight,
                    sortY = row * map.tileHeight,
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
                    tile.columnRun = cluster.columnRuns[row][col]
                end
                output[#output + 1] = tile
            end
        end

        for _, row in ipairs(Util.sortedKeys(masks)) do
            for _, col in ipairs(Util.sortedKeys(masks[row])) do
                emit(col, row, masks[row][col])
            end
        end
    end)
    compiled.flatGroundTerrain = flat
    compiled.elevatedTerrain = elevated
end

return terrainTiles
