---Mask-driven gameplay terrain fields (water, deep water, ice) and spatial queries.
---Builds merged rectangles/convex polygons from the same 4-bit dual-grid corner masks as visual terrain tiles,
---and supports Moonshire-style `coversTerrain` suppression from bridges and platform decks.
local mapGeometry = require("src.tilemap.mapGeometry")
local terrain = require("src.tilemap.terrain")

---@class TerrainFieldProfile
---@field id string Gameplay field kind (`"water"`, `"deepWater"`, `"ice"`).
---@field recede? number Inward inset in pixels.
---@field triangleCorners? boolean Emit corner triangles instead of squares for single/diagonal corner masks.

---@class TerrainFieldShape
---@field shape "rectangle"|"polygon" Logical shape kind.
---@field x number Left edge (rectangle) or polygon origin X in ground-plane pixels.
---@field y number Top edge (rectangle) or polygon origin Y in ground-plane pixels.
---@field width? number Rectangle width in pixels.
---@field height? number Rectangle height in pixels.
---@field poly? {x: number, y: number}[] Relative convex polygon points.
---@field id? string Field ID (`"water"`, `"deepWater"`, `"ice"`) or `"ground_elevation"` for covers.
---@field elevation? number Ground elevation in pixels.
---@field apex? integer Ground elevation in `TILE_Z` steps.
---@field terrainType? string Source terrain material ID.
---@field terrainLayer? string Source terrain paint layer.
---@field coversTerrain? boolean True for platforms/decks that suppress lower fields.
---@field surfaceOnly? boolean True when a cover requires `elevation <= maxSupportHeight`.

---@class TerrainFieldQueryOpts
---@field elevation? number Actor foot elevation in pixels. Defaults to 0.
---@field maxSupportHeight? number Highest support elevation considered for covers. Defaults to `elevation`.
---@field isInAir? boolean Airborne actors ignore ground fluids/ice. Defaults to false.

---@class TerrainFieldQueryResult
---@field kind "ground"|"water"|"deepWater"|"ice" Dominant surface kind.
---@field flags table<string, boolean> Set of matching field IDs (`water`, `deepWater`, `ice`).

---@class TerrainFieldStore
---@field cellSize number Spatial hash cell size in pixels.
---@field revision integer Monotonic mutation counter used by per-vessel query caches.
---@field shapes TerrainFieldShape[] Shapes added via `addShape`.
---@field coverShapes TerrainFieldShape[] Dynamic cover shapes replaced by `setCoverShapes`.
---@field buckets table<integer, table<integer, TerrainFieldShape[]>> Spatial hash `[cellY][cellX]`.
local TerrainFieldStore = {}

---@class terrainFields
local terrainFields = {}

local CELL_SIZE = 64
local ELEVATION_TOLERANCE = 0.5
-- Higher wins when a single point carries multiple field kinds (ice freezes water, deepWater supersedes shallow water).
local FIELD_PRIORITY = {
    ice = 3,
    deepWater = 2,
    water = 1,
}

local LAYER_RANK = {}
for i, layer in ipairs(terrain.LAYERS) do
    LAYER_RANK[layer] = i
end

-- Dual-grid corner stamps (`1=SE, 2=SW, 4=NW, 8=NE`, matching `terrain.VERTEX_STAMPS` and `tileRules.TERRAIN_MASK_NAMES`).
local CORNER_STAMPS = {
    { bit = 1, dx = -1, dy = -1, x = 1, y = 1 }, -- SE
    { bit = 2, dx = 1, dy = -1, x = 0, y = 1 }, -- SW
    { bit = 4, dx = 1, dy = 1, x = 0, y = 0 }, -- NW
    { bit = 8, dx = -1, dy = 1, x = 1, y = 0 }, -- NE
}

local EMPTY_SHAPES = {}
local STORE_MT = { __index = TerrainFieldStore }

---Return whether bit `bit` is set in `mask`.
---@param mask integer
---@param bit integer
---@return boolean
local function hasBit(mask, bit)
    return bit <= mask % (bit * 2)
end

---Resolve effective (inset-clamped) horizontal/vertical recede distances for a profile.
---@param profile TerrainFieldProfile
---@param width number
---@param height number
---@return number recedeX
---@return number recedeY
local function resolveRecede(profile, width, height)
    local recede = tonumber(profile.recede) or 0
    return math.max(0, math.min(width, recede)), math.max(0, math.min(height, recede))
end

---@param x number
---@param y number
---@param width number
---@param height number
---@return TerrainFieldShape
local function makeRect(x, y, width, height)
    return { shape = "rectangle", x = x, y = y, width = width, height = height }
end

---@param x number
---@param y number
---@param poly {x: number, y: number}[]
---@return TerrainFieldShape
local function makePolygon(x, y, poly)
    return { shape = "polygon", x = x, y = y, poly = poly }
end

---Build one corner shape (triangle when `triangle` is true, otherwise an inset corner rectangle).
---@param corner table
---@param x number
---@param y number
---@param width number
---@param height number
---@param innerWidth number
---@param innerHeight number
---@param triangle boolean
---@return TerrainFieldShape
local function buildCorner(corner, x, y, width, height, innerWidth, innerHeight, triangle)
    local x0 = corner.x * width
    local y0 = corner.y * height
    local x1 = x0 + corner.dx * innerWidth
    local y1 = y0 + corner.dy * innerHeight
    if triangle then
        return makePolygon(x, y, {
            { x = x0, y = y0 },
            { x = x1, y = y0 },
            { x = x0, y = y1 },
        })
    end
    return makeRect(x + math.min(x0, x1), y + math.min(y0, y1), innerWidth, innerHeight)
end

---Emit gameplay shapes for a 4-bit dual-grid corner mask (`1=SE, 2=SW, 4=NW, 8=NE`) at cell `(x, y, width, height)`.
---Mask `15` returns the full cell rectangle; edge masks return edge-anchored inset rectangles; concave
---three-corner masks return 5-point pentagons cutting the missing corner; single/diagonal corner masks
---return corner triangles (`triangleCorners = true`) or inset corner rectangles.
---@param mask integer 4-bit corner mask (`0..15`).
---@param x number Cell left edge in pixels.
---@param y number Cell top edge in pixels.
---@param width number Cell width in pixels.
---@param height number Cell height in pixels.
---@param profile? TerrainFieldProfile Optional field profile supplying `recede` and `triangleCorners`.
---@return TerrainFieldShape[]
function terrainFields.shapesForMask(mask, x, y, width, height, profile)
    profile = profile or {}
    if not mask or mask == 0 then
        return {}
    end

    local recedeX, recedeY = resolveRecede(profile, width, height)
    local innerWidth = width - recedeX
    local innerHeight = height - recedeY
    local triangleCorners = profile.triangleCorners == true

    if mask == 15 then
        return { makeRect(x, y, width, height) }
    elseif mask == 12 then -- N (NW + NE)
        return { makeRect(x, y, width, innerHeight) }
    elseif mask == 9 then -- E (SE + NE)
        return { makeRect(x + recedeX, y, innerWidth, height) }
    elseif mask == 3 then -- S (SE + SW)
        return { makeRect(x, y + recedeY, width, innerHeight) }
    elseif mask == 6 then -- W (SW + NW)
        return { makeRect(x, y, innerWidth, height) }
    elseif mask == 13 then -- CoSW (missing SW corner)
        return {
            makePolygon(x, y, {
                { x = 0, y = 0 },
                { x = width, y = 0 },
                { x = width, y = height },
                { x = recedeX, y = height },
                { x = 0, y = innerHeight },
            }),
        }
    elseif mask == 14 then -- CoSE (missing SE corner)
        return {
            makePolygon(x, y, {
                { x = 0, y = 0 },
                { x = width, y = 0 },
                { x = width, y = innerHeight },
                { x = innerWidth, y = height },
                { x = 0, y = height },
            }),
        }
    elseif mask == 7 then -- CoNE (missing NE corner)
        return {
            makePolygon(x, y, {
                { x = 0, y = 0 },
                { x = innerWidth, y = 0 },
                { x = width, y = recedeY },
                { x = width, y = height },
                { x = 0, y = height },
            }),
        }
    elseif mask == 11 then -- CoNW (missing NW corner)
        return {
            makePolygon(x, y, {
                { x = recedeX, y = 0 },
                { x = width, y = 0 },
                { x = width, y = height },
                { x = 0, y = height },
                { x = 0, y = recedeY },
            }),
        }
    end

    local shapes = {}
    for i = 1, #CORNER_STAMPS do
        local corner = CORNER_STAMPS[i]
        if hasBit(mask, corner.bit) then
            shapes[#shapes + 1] = buildCorner(corner, x, y, width, height, innerWidth, innerHeight, triangleCorners)
        end
    end
    return shapes
end

local function mergeKey(shape)
    return table.concat({
        tostring(shape.id),
        tostring(shape.elevation or 0),
        shape.coversTerrain and "1" or "0",
        shape.surfaceOnly and "1" or "0",
    }, "\0")
end

local function canMerge(a, b)
    return mergeKey(a) == mergeKey(b)
end

---One horizontal or vertical greedy merge pass over rectangles with the same `(id, elevation)`.
---@param shapes TerrainFieldShape[]
---@param horizontal boolean
---@return TerrainFieldShape[]
local function mergePass(shapes, horizontal)
    local keys = {}
    for i = 1, #shapes do
        keys[shapes[i]] = mergeKey(shapes[i])
    end
    table.sort(shapes, function(a, b)
        local keyA, keyB = keys[a], keys[b]
        if keyA ~= keyB then
            return keyA < keyB
        end
        if horizontal then
            if a.y ~= b.y then
                return a.y < b.y
            end
            if a.height ~= b.height then
                return a.height < b.height
            end
            return a.x < b.x
        end
        if a.x ~= b.x then
            return a.x < b.x
        end
        if a.width ~= b.width then
            return a.width < b.width
        end
        return a.y < b.y
    end)

    local merged = {}
    for i = 1, #shapes do
        local shape = shapes[i]
        local previous = merged[#merged]
        local adjacent = previous ~= nil and canMerge(previous, shape)
        if adjacent and horizontal then
            adjacent = previous.y == shape.y
                and previous.height == shape.height
                and previous.x + previous.width == shape.x
        elseif adjacent then
            adjacent = previous.x == shape.x
                and previous.width == shape.width
                and previous.y + previous.height == shape.y
        end
        if adjacent then
            if horizontal then
                previous.width = previous.width + shape.width
            else
                previous.height = previous.height + shape.height
            end
        else
            merged[#merged + 1] = shape
        end
    end
    return merged
end

---Greedily merge same-`(id, elevation)` rectangles horizontally then vertically until stable.
---Polygons are preserved as convex shapes and appended unchanged.
---@param shapes TerrainFieldShape[]
---@return TerrainFieldShape[]
function terrainFields.mergeShapes(shapes)
    local rects, polygons = {}, {}
    for i = 1, #shapes do
        local shape = Util.shallowCopy(shapes[i])
        if shape.shape == "rectangle" then
            rects[#rects + 1] = shape
        else
            polygons[#polygons + 1] = shape
        end
    end

    local previousCount
    repeat
        previousCount = #rects
        rects = mergePass(rects, true)
        rects = mergePass(rects, false)
    until #rects == previousCount

    local merged = {}
    for i = 1, #rects do
        merged[#merged + 1] = rects[i]
    end
    for i = 1, #polygons do
        merged[#merged + 1] = polygons[i]
    end
    return merged
end

local function pointInRect(shape, x, y)
    local width = shape.width or 0
    local height = shape.height or 0
    return x >= shape.x and x < shape.x + width and y >= shape.y and y < shape.y + height
end

local function pointOnSegment(px, py, ax, ay, bx, by)
    local cross = (bx - ax) * (py - ay) - (by - ay) * (px - ax)
    if math.abs(cross) > 1e-6 then
        return false
    end
    return px >= math.min(ax, bx) - 1e-6
        and px <= math.max(ax, bx) + 1e-6
        and py >= math.min(ay, by) - 1e-6
        and py <= math.max(ay, by) + 1e-6
end

local function pointInPolygon(shape, x, y)
    local poly = shape.poly
    local count = poly and #poly or 0
    if count < 3 then
        return false
    end
    local inside = false
    local last = poly[count]
    local ax, ay = shape.x + last.x, shape.y + last.y
    for i = 1, count do
        local point = poly[i]
        local bx, by = shape.x + point.x, shape.y + point.y
        if pointOnSegment(x, y, ax, ay, bx, by) then
            return true
        end
        if (ay > y) ~= (by > y) then
            local intersectX = (bx - ax) * (y - ay) / (by - ay) + ax
            if x < intersectX then
                inside = not inside
            end
        end
        ax, ay = bx, by
    end
    return inside
end

---Return whether `(x, y)` lies inside a rectangle or convex polygon shape.
---@param shape TerrainFieldShape
---@param x number
---@param y number
---@return boolean
local function shapeContains(shape, x, y)
    if shape.shape == "rectangle" then
        return pointInRect(shape, x, y)
    elseif shape.shape == "polygon" then
        return pointInPolygon(shape, x, y)
    end
    return false
end

---Compute the axis-aligned bounds of a shape for spatial hash insertion.
---@param shape TerrainFieldShape
---@return number minX
---@return number minY
---@return number maxX
---@return number maxY
local function shapeBounds(shape)
    if shape.shape == "rectangle" then
        local width, height = shape.width or 0, shape.height or 0
        return shape.x, shape.y, shape.x + width, shape.y + height
    end
    local poly = shape.poly or {}
    if #poly == 0 then
        return shape.x, shape.y, shape.x, shape.y
    end
    local minX, minY = math.huge, math.huge
    local maxX, maxY = -math.huge, -math.huge
    for i = 1, #poly do
        local point = poly[i]
        local px, py = shape.x + point.x, shape.y + point.y
        if px < minX then
            minX = px
        end
        if px > maxX then
            maxX = px
        end
        if py < minY then
            minY = py
        end
        if py > maxY then
            maxY = py
        end
    end
    return minX, minY, maxX, maxY
end

---Insert `shape` into every spatial hash cell overlapped by its bounding box.
---@param shape TerrainFieldShape
---@return nil
function TerrainFieldStore:_insertShape(shape)
    local minX, minY, maxX, maxY = shapeBounds(shape)
    local cellSize = self.cellSize
    local minCX, maxCX = math.floor(minX / cellSize), math.floor(maxX / cellSize)
    local minCY, maxCY = math.floor(minY / cellSize), math.floor(maxY / cellSize)
    for cy = minCY, maxCY do
        local row = self.buckets[cy]
        if not row then
            row = {}
            self.buckets[cy] = row
        end
        for cx = minCX, maxCX do
            local bucket = row[cx]
            if not bucket then
                bucket = {}
                row[cx] = bucket
            end
            bucket[#bucket + 1] = shape
        end
    end
end

---Add a shape to the store (static terrain fields or one-off dynamic shapes).
---@param shape TerrainFieldShape
---@return TerrainFieldShape
function TerrainFieldStore:addShape(shape)
    assert(type(shape) == "table" and shape.shape, "Terrain field shape requires a shape kind")
    self.shapes[#self.shapes + 1] = shape
    self:_insertShape(shape)
    self.revision = self.revision + 1
    return shape
end

---Remove all static and dynamic shapes from the store.
---@return nil
function TerrainFieldStore:clear()
    self.shapes = {}
    self.coverShapes = {}
    self.buckets = {}
    self.revision = self.revision + 1
end

---Replace dynamic cover shapes (e.g. bridges and `walkableTop` props) without wiping static terrain fields.
---@param shapes? TerrainFieldShape[]
---@return nil
function TerrainFieldStore:setCoverShapes(shapes)
    self.coverShapes = {}
    self.buckets = {}
    for i = 1, #self.shapes do
        self:_insertShape(self.shapes[i])
    end
    if shapes then
        for i = 1, #shapes do
            local shape = shapes[i]
            self.coverShapes[#self.coverShapes + 1] = shape
            self:_insertShape(shape)
        end
    end
    self.revision = self.revision + 1
end

---Return the spatial-hash bucket containing `(x, y)`, or an empty read-only list.
---@param x number
---@param y number
---@return TerrainFieldShape[]
function TerrainFieldStore:_shapesAt(x, y)
    local row = self.buckets[math.floor(y / self.cellSize)]
    local bucket = row and row[math.floor(x / self.cellSize)]
    return bucket or EMPTY_SHAPES
end

---Resolve the gameplay field at ground-plane pixel `(x, y)` for an actor standing at `opts.elevation`.
---Pass 1 finds the highest covering platform (`coversTerrain`) that can support the actor;
---Pass 2 collects matching field IDs at the actor elevation, suppressing lower fluid/ice/hazard
---fields covered by that platform (bridges suppress water underneath).
---@param x number Ground-plane X in pixels.
---@param y number Ground-plane Y in pixels.
---@param opts? TerrainFieldQueryOpts
---@return TerrainFieldQueryResult
function TerrainFieldStore:atPosition(x, y, opts)
    opts = opts or {}
    local elevation = opts.elevation or 0
    local maxSupportHeight = opts.maxSupportHeight or elevation
    local isInAir = opts.isInAir == true

    if isInAir then
        return { kind = "ground", flags = {} }
    end

    local candidates = self:_shapesAt(x, y)

    local coverElev = nil
    for i = 1, #candidates do
        local shape = candidates[i]
        if
            shape.coversTerrain
            and (not shape.surfaceOnly or (shape.elevation or 0) <= maxSupportHeight)
            and shapeContains(shape, x, y)
        then
            local shapeElev = shape.elevation or 0
            if coverElev == nil or shapeElev > coverElev then
                coverElev = shapeElev
            end
        end
    end

    local flags = {}
    local kind = "ground"
    local bestPriority = 0
    for i = 1, #candidates do
        local shape = candidates[i]
        local id = shape.id
        if type(id) == "string" and not shape.coversTerrain then
            local shapeElev = shape.elevation or 0
            local matchesElevation = math.abs(shapeElev - elevation) <= ELEVATION_TOLERANCE
            local notCovered = coverElev == nil or shapeElev > coverElev
            if matchesElevation and notCovered and shapeContains(shape, x, y) then
                flags[id] = true
                local priority = FIELD_PRIORITY[id] or 0
                if priority > bestPriority then
                    bestPriority = priority
                    kind = id
                end
            end
        end
    end

    return { kind = kind, flags = flags }
end

---Construct an empty `TerrainFieldStore` spatial hash.
---@return TerrainFieldStore
function TerrainFieldStore.new()
    return setmetatable({
        cellSize = CELL_SIZE,
        revision = 0,
        shapes = {},
        coverShapes = {},
        buckets = {},
    }, STORE_MT)
end

---Construct an empty terrain field store (uniform 64px spatial hash with revision counter).
---@return TerrainFieldStore
function terrainFields.newStore()
    return TerrainFieldStore.new()
end

---Compile gameplay field shapes for every painted terrain material that has a field profile.
---Skips cells without a terrain receiver and cells covered by a block above their paint height.
---@param map MapData
---@param compiled CompiledMap
---@return TerrainFieldStore
function terrainFields.build(map, compiled)
    local previous = compiled.terrainFields
    local store = terrainFields.newStore()
    if previous then
        store.revision = previous.revision
    end
    local shapes = {}
    local tileWidth, tileHeight = map.tileWidth, map.tileHeight

    -- Record the highest paint layer with a full cell cover (`mask == 15`) at each `(z, row, col)`
    -- so higher-layer terrain (e.g. dirt on `accent` over water on `floor`) suppresses lower fields.
    ---@type table<integer, table<integer, table<integer, integer>>>
    local highestFullLayer = {}
    terrain.eachMaterial(map.terrain, function(z, layer, _, vertices)
        local rank = LAYER_RANK[layer] or 0
        local masks = terrain.cornerMasks(map, vertices)
        for row, cols in pairs(masks) do
            for col, mask in pairs(cols) do
                if mask == 15 then
                    local byRow = highestFullLayer[z]
                    if not byRow then
                        byRow = {}
                        highestFullLayer[z] = byRow
                    end
                    local byCol = byRow[row]
                    if not byCol then
                        byCol = {}
                        byRow[row] = byCol
                    end
                    if rank > (byCol[col] or 0) then
                        byCol[col] = rank
                    end
                end
            end
        end
    end)

    terrain.eachMaterial(map.terrain, function(z, layer, name, vertices)
        local profile = TileAtlas.getTerrainFieldProfile(name)
        if profile and profile.id then
            local rank = LAYER_RANK[layer] or 0
            local fullByRow = highestFullLayer[z]
            local elevation = Height.toPixels(z)
            local masks = terrain.cornerMasks(map, vertices)
            for _, row in ipairs(Util.sortedKeys(masks)) do
                local fullByCol = fullByRow and fullByRow[row]
                for _, col in ipairs(Util.sortedKeys(masks[row])) do
                    local mask = masks[row][col]
                    local coveredByHigherLayer = fullByCol ~= nil and (fullByCol[col] or 0) > rank
                    if
                        mask
                        and mask ~= 0
                        and not coveredByHigherLayer
                        and terrain.receiver(map, compiled, col, row, z) ~= nil
                        and not mapGeometry.isCoveredAbove(map, col, row, z)
                    then
                        local cellShapes = terrainFields.shapesForMask(
                            mask,
                            (col - 1) * tileWidth,
                            (row - 1) * tileHeight,
                            tileWidth,
                            tileHeight,
                            profile
                        )
                        for i = 1, #cellShapes do
                            local shape = cellShapes[i]
                            shape.id = profile.id
                            shape.elevation = elevation
                            shape.apex = z
                            shape.terrainType = name
                            shape.terrainLayer = layer
                            shapes[#shapes + 1] = shape
                        end
                    end
                end
            end
        end
    end)

    local merged = terrainFields.mergeShapes(shapes)
    for i = 1, #merged do
        store:addShape(merged[i])
    end

    if previous and previous.coverShapes and #previous.coverShapes > 0 then
        store:setCoverShapes(previous.coverShapes)
    end
    if previous and store.revision <= previous.revision then
        store.revision = previous.revision + 1
    end
    compiled.terrainFields = store
    return store
end

terrainFields.TerrainFieldStore = TerrainFieldStore

return terrainFields
