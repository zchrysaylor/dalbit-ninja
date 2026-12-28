---Sparse vertex paint and receiver queries. A material at one vertex contributes a corner to four cells.
local grid = require("src.tilemap.grid")
local mapGeometry = require("src.tilemap.mapGeometry")

---@alias TerrainStore table<integer, table<string, table<integer, table<integer, string>>>>

---@class terrain
local terrain = {}

terrain.LAYERS = { "floor", "grit", "turf", "accent" }

terrain.VERTEX_STAMPS = {
    { -1, -1, 1 }, -- SE
    { 0, -1, 2 }, -- SW
    { 0, 0, 4 }, -- NW
    { -1, 0, 8 }, -- NE
}

local layerOrder = {}
for i, layer in ipairs(terrain.LAYERS) do
    layerOrder[layer] = i
end

---Derive per-cell dual-grid corner masks (`1=SE, 2=SW, 4=NW, 8=NE`) from a sparse vertex lookup.
---Shared by visual terrain tiles and gameplay terrain fields so the two never drift out of sync.
---@param map MapData
---@param vertices table<integer, table<integer, boolean>> Sparse `[vy][vx] = true` painted vertices.
---@return table<integer, table<integer, integer>> masks `masks[row][col] = mask`.
function terrain.cornerMasks(map, vertices)
    local masks = {}
    for y, row in pairs(vertices) do
        for x in pairs(row) do
            for _, stamp in ipairs(terrain.VERTEX_STAMPS) do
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

---Return the terrain material at vertex `(x, y, z)` on `layer`, or nil if unpainted.
---@param store TerrainStore
---@param x integer
---@param y integer
---@param z integer
---@param layer string
---@return string?
function terrain.get(store, x, y, z, layer)
    local layers = store[z]
    local rows = layers and layers[layer]
    local row = rows and rows[y]
    return row and row[x]
end

---Set or erase the terrain material at vertex `(x, y, z)` on `layer`.
---@param store TerrainStore
---@param x integer
---@param y integer
---@param z integer
---@param layer string
---@param value string?
---@return boolean changed
function terrain.set(store, x, y, z, layer, value)
    assert(z >= 0 and layerOrder[layer], "Invalid terrain height or layer")
    if terrain.get(store, x, y, z, layer) == value then
        return false
    end

    local layers = store[z] or {}
    local rows = layers[layer] or {}
    local row = rows[y] or {}
    row[x] = value
    -- Drop empty branches on erase so a reverted stroke leaves the original data.
    rows[y] = next(row) and row
    layers[layer] = next(rows) and rows
    store[z] = next(layers) and layers
    return true
end

---Fill a rectangular vertex span inside `store` from a serialized `TerrainSpec`.
---@param store TerrainStore
---@param spec TerrainSpec
---@param bounds? fun(vx: integer, vy: integer): boolean Optional vertex bounds validator.
---@return nil
function terrain.addRect(store, spec, bounds)
    local width = spec.vxSpan or 1
    local height = spec.vySpan or 1
    assert(spec.type and width >= 1 and height >= 1, "Invalid terrain rectangle")
    local z = spec.z or 0
    local layer = spec.layer or "floor"
    for y = spec.vy, spec.vy + height - 1 do
        for x = spec.vx, spec.vx + width - 1 do
            assert(not bounds or bounds(x, y), "Terrain vertex outside map")
            terrain.set(store, x, y, z, layer, spec.type)
        end
    end
end

---Resolve what kind of terrain receiver exists at `(col, row, z)`.
---Shared by the terrain compiler, editor preview, and editor commit so all three agree exactly.
---@param mapData MapData
---@param compiled CompiledMap
---@param col integer
---@param row integer
---@param z integer
---@return "ground"|"backing"|"cap"|nil kind
---@return CompiledTileRecord|integer|nil receiver Backing record (`"backing"`) or cluster ID (`"cap"`).
function terrain.receiver(mapData, compiled, col, row, z)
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

---Visit each painted `(z, layer, material, vertices)` group in deterministic order.
---@param store TerrainStore
---@param visit fun(z: integer, layer: string, material: string, vertices: table<integer, table<integer, boolean>>)
---@return nil
function terrain.eachMaterial(store, visit)
    for _, z in ipairs(Util.sortedKeys(store)) do
        for _, layer in ipairs(terrain.LAYERS) do
            local materials = {}
            for y, row in pairs(store[z][layer] or {}) do
                for x, name in pairs(row) do
                    local vertices = materials[name] or {}
                    materials[name] = vertices
                    vertices[y] = vertices[y] or {}
                    vertices[y][x] = true
                end
            end
            for _, name in ipairs(Util.sortedKeys(materials)) do
                visit(z, layer, name, materials[name])
            end
        end
    end
end

---Pack sparse terrain vertices into deterministic non-overlapping `TerrainSpec` rectangles.
---@param store TerrainStore
---@return TerrainSpec[]
function terrain.pack(store)
    local specs = {}
    terrain.eachMaterial(store, function(z, layer, name, vertices)
        for _, rect in ipairs(grid.packRectangles(vertices)) do
            specs[#specs + 1] = {
                vx = rect.x,
                vy = rect.y,
                type = name,
                vxSpan = rect.xSpan > 1 and rect.xSpan or nil,
                vySpan = rect.ySpan > 1 and rect.ySpan or nil,
                z = z > 0 and z or nil,
                layer = layer ~= "floor" and layer or nil,
            }
        end
    end)
    table.sort(specs, function(a, b)
        if a.z ~= b.z then
            return (a.z or 0) < (b.z or 0)
        end
        if a.layer ~= b.layer then
            return layerOrder[a.layer or "floor"] < layerOrder[b.layer or "floor"]
        end
        if a.vy ~= b.vy then
            return a.vy < b.vy
        end
        return a.vx < b.vx
    end)
    return specs
end

return terrain
