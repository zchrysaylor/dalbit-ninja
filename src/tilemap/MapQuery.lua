---Runtime spatial query facade combining saved `MapData`, latest `CompiledMap`, and live platform decks.
---Keeps compiled cluster IDs, wall faces, top overhang, and runtime bridge platforms off `MapData`,
---and serves as the single query interface (read-only for consumers; `Realm` updates decks via `setPlatforms`)
---for `Height`, `NavGraph`, `Lens`, `TileRenderer`, and `EditorState`.

local terrain = require("src.tilemap.terrain")

---@class PlatformRecord
---@field left number Ground-plane left X in pixels.
---@field right number Ground-plane right X in pixels.
---@field top number Ground-plane top Y in pixels.
---@field bottom number Ground-plane bottom Y in pixels.
---@field elevation number Walkable deck height in pixels.
---@field underside number Underside ceiling height in pixels (`elevation - thickness`).
---@field thickness number Deck thickness in pixels.
---@field surfaceOnly boolean True when actors underneath do not snap up through the deck.
---@field noStepUp? boolean True for walkableTop props that must be jumped onto (no grounded auto-climb).
---@field isSolidTop? boolean True for ground-resting solid walkableTop props (not floating decks).
---@field owner Husk Owning Husk entity (used for sprite masking & draw sorting).

---@class SurfacePickHit
---@field col integer 1-based column.
---@field row integer 1-based row.
---@field apex integer Surface height in `TILE_Z` steps.
---@field clusterId? integer Supporting or owning cluster ID, or nil for ground.
---@field wallFace? WallFaceRecord Exposed cliff face hit when picking a wall.
---@field platform? PlatformRecord Runtime platform deck (bridge) hit when picking a platform.

---@class MapQuery
---@field mapData MapData Authoritative map data.
---@field compiledMap CompiledMap Latest compiled geometry and tile data.
---@field platforms PlatformRecord[] Active runtime platform decks (e.g. bridges).
---@field width integer Room width in cells (mirrored for camera bounds).
---@field height integer Room height in cells (mirrored for camera bounds).
---@field tileWidth integer Tile footprint width in pixels (mirrored for camera bounds).
---@field tileHeight integer Tile footprint height in pixels (mirrored for camera bounds).
---@field topOverhangPx number Pixels north-edge elevated tiles project above `y = 0` (mirrored for camera bounds).
local MapQuery = {}
MapQuery.__index = MapQuery

---Replace the active runtime platform list (e.g. when a bridge Husk spawns or is removed without recompiling).
---Also converts each walkable deck into a `coversTerrain` rectangle on the compiled terrain field store.
---@param platforms PlatformRecord[]?
---@return nil
function MapQuery:setPlatforms(platforms)
    self.platforms = platforms or {}
    local store = self.compiledMap and self.compiledMap.terrainFields
    if not store then
        return
    end

    local covers = {}
    for i = 1, #self.platforms do
        local deck = self.platforms[i]
        covers[#covers + 1] = {
            coversTerrain = true,
            id = "ground_elevation",
            shape = "rectangle",
            x = deck.left,
            y = deck.top,
            width = deck.right - deck.left,
            height = deck.bottom - deck.top,
            elevation = deck.elevation,
            surfaceOnly = deck.surfaceOnly,
        }
    end
    store:setCoverShapes(covers)
end

---Return the active runtime platform decks.
---@return PlatformRecord[]
function MapQuery:getPlatforms()
    return self.platforms
end

---Return whether cell `(col, row)` lies within room bounds.
---@param col integer
---@param row integer
---@return boolean
function MapQuery:inBounds(col, row)
    return self.mapData:inBounds(col, row)
end

---Return the `MapCell` at `(col, row)`, or nil if out of bounds.
---@param col integer
---@param row integer
---@return MapCell?
function MapQuery:getCell(col, row)
    return self.mapData:getCell(col, row)
end

---Convert a ground-plane pixel point to 1-based cell coordinates `(col, row)`.
---@param x number
---@param y number
---@return integer col
---@return integer row
function MapQuery:worldToCell(x, y)
    return self.mapData:worldToCell(x, y)
end

---Return the nominal map pixel width and height.
---@return number widthPx
---@return number heightPx
function MapQuery:getPixelDimensions()
    return self.mapData:getPixelDimensions()
end

local function contains(deck, x, y)
    return x >= deck.left and x < deck.right and y >= deck.top and y < deck.bottom
end

---Return the highest block surface at cell `(col, row)` at or below `maxApex` (in `TILE_Z` steps).
---Layers are ordered from bottom to top; zero is ground, nil is void.
---Ignores runtime platform decks (use `surfaceAtPoint` for pixel-space queries including decks).
---@param col integer
---@param row integer
---@param maxApex integer
---@return integer? apex
---@return integer? clusterId
function MapQuery:surfaceAt(col, row, maxApex)
    local cell = self:getCell(col, row)
    if not cell then
        return nil
    end
    for i = #cell.layers, 1, -1 do
        local top = cell.layers[i].top
        if top <= maxApex then
            return top, self.compiledMap.surfaceClusterIds[row][col][top]
        end
    end
    if maxApex >= 0 and self.mapData:hasGround(col, row) then
        return 0
    end
    return nil
end

---Find the nearest ceiling above a point. Footprint samples touching a wall
---can still jump alongside it, but a nav node cannot stand inside it.
---@param x number
---@param y number
---@param z number
---@return number ceiling
---@return boolean insideSolid
function MapQuery:ceilingAt(x, y, z)
    local cell = self:getCell(self:worldToCell(x, y))
    local ceiling, inside = math.huge, false
    if cell then
        for _, layer in ipairs(cell.layers) do
            local base = Height.toPixels(layer.bottom)
            if base > z then
                ceiling = base
                break
            end
            if Height.toPixels(layer.top) > z then
                inside = true
            end
        end
    end
    for _, deck in ipairs(self.platforms) do
        -- Solid ground props have no walkable space underneath, so only floating decks act as ceilings.
        if not deck.isSolidTop and contains(deck, x, y) and deck.elevation > z then
            if deck.underside <= z then
                inside = true
            else
                ceiling = math.min(ceiling, deck.underside)
            end
        end
    end
    return ceiling, inside
end

---Return the highest walkable surface at ground-plane pixel `(worldX, worldY)` reachable from `currentZ` up to `maxZ`.
---Checks both the cell matrix and runtime platform decks (bridges and walkableTop props).
---`noStepUp` decks are reachable only from at or above their top, so they must be jumped onto.
---@param worldX number
---@param worldY number
---@param maxZ number Maximum surface elevation in pixels (e.g. `worldZ + stepUp`).
---@param currentZ? number Actor's current `worldZ` in pixels; defaults to `maxZ`.
---@return number? elevationPx Highest reachable elevation in pixels, or nil over void.
---@return integer? clusterId Supporting block cluster ID, or nil for ground/platform.
---@return PlatformRecord? platform Supporting platform deck when standing on a bridge, or nil.
function MapQuery:surfaceAtPoint(worldX, worldY, maxZ, currentZ)
    local curZ = currentZ ~= nil and currentZ or maxZ
    local col, row = self.mapData:worldToCell(worldX, worldY)
    local cellApex, cellClusterId = self:surfaceAt(col, row, Height.floorSteps(maxZ))
    local bestElev = cellApex and Height.toPixels(cellApex)
    local bestClusterId = cellClusterId
    local bestPlatform = nil

    local platforms = self.platforms
    for i = 1, #platforms do
        local plat = platforms[i]
        local reachable
        if plat.noStepUp then
            reachable = plat.elevation <= curZ
        else
            reachable = plat.elevation <= maxZ and (not plat.surfaceOnly or curZ >= plat.elevation - STEP_UP)
        end
        if reachable and contains(plat, worldX, worldY) then
            if not bestElev or plat.elevation > bestElev then
                bestElev = plat.elevation
                bestClusterId = nil
                bestPlatform = plat
            end
        end
    end

    return bestElev, bestClusterId, bestPlatform
end

---Pick the frontmost visible surface (top cap, runtime platform deck, or exposed cliff wall face)
---under visual point `(worldX, worldY)`.
---@param worldX number
---@param worldY number
---@return SurfacePickHit?
function MapQuery:pickSurfaceAt(worldX, worldY)
    local mapData = self.mapData
    local topHit = nil
    local col = math.floor(worldX / mapData.tileWidth) + 1
    for apex = mapData.maxApex, 0, -1 do
        local row = math.floor((worldY + Height.toPixels(apex)) / mapData.tileHeight) + 1
        local surface, clusterId = self:surfaceAt(col, row, apex)
        if surface == apex then
            topHit = { col = col, row = row, apex = apex, clusterId = clusterId }
            break
        end
    end

    local topElev = topHit and Height.toPixels(topHit.apex) or -math.huge
    for _, deck in ipairs(self.platforms) do
        local groundY = worldY + deck.elevation
        if deck.elevation > topElev and contains(deck, worldX, groundY) then
            local _, row = self:worldToCell(worldX, groundY)
            if self:inBounds(col, row) then
                topHit = { col = col, row = row, apex = Height.fromPixels(deck.elevation), platform = deck }
                topElev = deck.elevation
            end
        end
    end

    -- Faces are sorted north to south, then by apex. The last matching face
    -- wins unless a cap or deck is farther south or higher on the same row.
    local faces = self.compiledMap.wallFaces[col] or {}
    for i = #faces, 1, -1 do
        local face = faces[i]
        if face.top <= worldY and worldY < face.bottom then
            if
                not topHit
                or face.row > topHit.row
                or (face.row == topHit.row and Height.toPixels(face.apex) > topElev)
            then
                return { col = col, row = face.row, apex = face.apex, clusterId = face.clusterId, wallFace = face }
            end
            break
        end
    end
    return topHit
end

---Return true if cell `(col, row)` has a visible surface or `capBacking` underlay that receives terrain paint at height `z`.
---@param col integer
---@param row integer
---@param z integer
---@return boolean
function MapQuery:canCellReceiveTerrain(col, row, z)
    return terrain.receiver(self.mapData, self.compiledMap, col, row, z) ~= nil
end

---Return true if painting dual-grid vertex `(vx, vy)` at height `z` touches at least one receiving cell.
---@param vx integer
---@param vy integer
---@param z integer
---@return boolean
function MapQuery:canVertexReceiveTerrain(vx, vy, z)
    return self:canCellReceiveTerrain(vx - 1, vy - 1, z)
        or self:canCellReceiveTerrain(vx, vy - 1, z)
        or self:canCellReceiveTerrain(vx, vy, z)
        or self:canCellReceiveTerrain(vx - 1, vy, z)
end

---Return the gameplay terrain field result at ground-plane pixel `(worldX, worldY)` for `elevation`.
---@param worldX number Ground-plane X in pixels.
---@param worldY number Ground-plane Y in pixels.
---@param elevation? number Actor foot elevation in pixels (defaults to `opts.elevation` or `0`).
---@param opts? TerrainFieldQueryOpts Optional `maxSupportHeight` and `isInAir` overrides.
---@return TerrainFieldQueryResult
function MapQuery:terrainFieldAt(worldX, worldY, elevation, opts)
    local store = self.compiledMap and self.compiledMap.terrainFields
    if not store then
        return { kind = "ground", flags = {} }
    end
    opts = opts or {}
    return store:atPosition(worldX, worldY, {
        elevation = elevation or opts.elevation or 0,
        maxSupportHeight = opts.maxSupportHeight,
        isInAir = opts.isInAir,
    })
end

---Return the mutation revision of the compiled terrain field store (used for cache fingerprints).
---@return integer
function MapQuery:getTerrainFieldsRevision()
    local store = self.compiledMap and self.compiledMap.terrainFields
    return store and store.revision or 0
end

---Create a runtime `MapQuery` facade over `(mapData, compiledMap, platforms)`.
---@param mapData MapData
---@param compiledMap CompiledMap
---@param platforms? PlatformRecord[]
---@return MapQuery
function MapQuery.new(mapData, compiledMap, platforms)
    assert(mapData, "MapQuery.new requires mapData")
    assert(compiledMap, "MapQuery.new requires compiledMap")

    local self = setmetatable({}, MapQuery)
    self.mapData = mapData
    self.compiledMap = compiledMap
    self.platforms = {}
    self.width = mapData.width
    self.height = mapData.height
    self.tileWidth = mapData.tileWidth
    self.tileHeight = mapData.tileHeight
    self.topOverhangPx = compiledMap.topOverhangPx or 0
    self:setPlatforms(platforms)
    return self
end

return MapQuery
