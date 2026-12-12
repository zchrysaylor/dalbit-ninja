---Sparse vertex paint. A material at one vertex contributes a corner to four cells.
local grid = require("src.tilemap.grid")
local terrain = { layers = { "floor", "grit", "turf", "accent" } }
local layerOrder = {}
for i, layer in ipairs(terrain.layers) do
    layerOrder[layer] = i
end

function terrain.get(store, x, y, z, layer)
    local layers = store[z]
    local rows = layers and layers[layer]
    local row = rows and rows[y]
    return row and row[x]
end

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

---@param map MapData
---@param spec TerrainSpec
function terrain.addRect(map, spec)
    local w, h = spec.vxSpan or 1, spec.vySpan or 1
    assert(spec.type and w >= 1 and h >= 1, "Invalid terrain rectangle")
    for y = spec.vy, spec.vy + h - 1 do
        for x = spec.vx, spec.vx + w - 1 do
            map:setTerrainVertex(x, y, spec.z or 0, spec.layer or "floor", spec.type)
        end
    end
end

-- Both packing and autotiling operate on one material at a time.
function terrain.eachMaterial(store, visit)
    for _, z in ipairs(grid.sortedKeys(store)) do
        for _, layer in ipairs(terrain.layers) do
            local materials = {}
            for y, row in pairs(store[z][layer] or {}) do
                for x, name in pairs(row) do
                    local vertices = materials[name] or {}
                    materials[name] = vertices
                    vertices[y] = vertices[y] or {}
                    vertices[y][x] = true
                end
            end
            for _, name in ipairs(grid.sortedKeys(materials)) do
                visit(z, layer, name, materials[name])
            end
        end
    end
end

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
