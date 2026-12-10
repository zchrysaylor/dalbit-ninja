---Runtime spatial query facade combining saved `MapData`, latest `CompiledMap`, and live platform decks.
---Keeps compiled cluster IDs, wall faces, top overhang, and runtime bridge platforms off `MapData`,
---and serves as the single read-only query interface for `Height`, `NavGraph`, `Lens`, `TileRenderer`, and `EditorState`.

---@class PlatformRecord
---@field left number Ground-plane left X in pixels.
---@field right number Ground-plane right X in pixels.
---@field top number Ground-plane top Y in pixels.
---@field bottom number Ground-plane bottom Y in pixels.
---@field elevation number Walkable deck height in pixels.
---@field underside number Underside ceiling height in pixels (`elevation - thickness`).
---@field thickness number Deck thickness in pixels.
---@field surfaceOnly boolean True when actors underneath do not snap up through the deck.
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
---@param platforms PlatformRecord[]?
---@return nil
function MapQuery:setPlatforms(platforms)
    self.platforms = platforms or {}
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

---Return the highest walkable cell surface at `(col, row)` whose top is at or below `maxApex`.
---Returns `(0, nil)` for ground level or out-of-bounds cells.
---@param col integer
---@param row integer
---@param maxApex integer
---@return integer apex Surface height in `TILE_Z` steps (0 for ground).
---@return integer? clusterId Supporting cluster ID, or nil for ground.
function MapQuery:surfaceAt(col, row, maxApex)
    local cell = self.mapData:getCell(col, row)
    if not cell then
        return 0, nil
    end

    local bestApex = 0
    local layers = cell.layers
    for i = 1, #layers do
        local top = layers[i].top
        if top <= maxApex and top > bestApex then
            bestApex = top
        end
    end

    if bestApex == 0 then
        return 0, nil
    end

    local surfaceClusterIds = self.compiledMap.surfaceClusterIds
    local rowMap = surfaceClusterIds[row]
    local colMap = rowMap and rowMap[col]
    return bestApex, colMap and colMap[bestApex] or nil
end

---Return the highest walkable surface at ground-plane pixel `(worldX, worldY)` reachable from `currentZ` up to `maxZ`.
---Checks both the cell matrix and runtime `surfaceOnly` platform decks (bridges).
---@param worldX number
---@param worldY number
---@param maxZ number Maximum surface elevation in pixels (e.g. `worldZ + stepUp`).
---@param currentZ? number Actor's current `worldZ` in pixels; defaults to `maxZ`.
---@return number elevationPx Highest reachable surface elevation in pixels (0 for ground).
---@return integer? clusterId Supporting block cluster ID, or nil for ground/platform.
---@return PlatformRecord? platform Supporting platform deck when standing on a bridge, or nil.
function MapQuery:surfaceAtPoint(worldX, worldY, maxZ, currentZ)
    local curZ = currentZ ~= nil and currentZ or maxZ
    local col, row = self.mapData:worldToCell(worldX, worldY)
    local cellApex, cellClusterId = self:surfaceAt(col, row, Height.floorSteps(maxZ))
    local bestElev = Height.toPixels(cellApex)
    local bestClusterId = cellClusterId
    local bestPlatform = nil

    local platforms = self.platforms
    for i = 1, #platforms do
        local plat = platforms[i]
        if
            worldX >= plat.left
            and worldX < plat.right
            and worldY >= plat.top
            and worldY < plat.bottom
            and plat.elevation <= maxZ
            and (not plat.surfaceOnly or curZ >= plat.elevation - STEP_UP)
        then
            if plat.elevation > bestElev then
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
    for apex = mapData.maxApex, 0, -1 do
        local col = math.floor(worldX / mapData.tileWidth) + 1
        local row = math.floor((worldY + Height.toPixels(apex)) / mapData.tileHeight) + 1
        if mapData:inBounds(col, row) then
            if apex == 0 then
                topHit = { col = col, row = row, apex = 0, clusterId = nil }
                break
            end
            local surfaceApex, clusterId = self:surfaceAt(col, row, apex)
            if surfaceApex == apex then
                topHit = { col = col, row = row, apex = apex, clusterId = clusterId }
                break
            end
        end
    end

    local platforms = self.platforms
    for i = 1, #platforms do
        local plat = platforms[i]
        local groundY = worldY + plat.elevation
        if worldX >= plat.left and worldX < plat.right and groundY >= plat.top and groundY < plat.bottom then
            local col, row = mapData:worldToCell(worldX, groundY)
            if mapData:inBounds(col, row) then
                local topElev = topHit
                        and (topHit.platform and topHit.platform.elevation or Height.toPixels(topHit.apex))
                    or -math.huge
                if not topHit or plat.elevation > topElev then
                    topHit = {
                        col = col,
                        row = row,
                        apex = Height.fromPixels(plat.elevation),
                        clusterId = nil,
                        platform = plat,
                    }
                end
            end
        end
    end

    local wallFaces = self.compiledMap.wallFaces
    if wallFaces then
        local col = math.floor(worldX / mapData.tileWidth) + 1
        local faces = wallFaces[col]
        if faces then
            local bestFace = nil
            for i = 1, #faces do
                local face = faces[i]
                if face.top <= worldY and worldY < face.bottom then
                    if
                        not bestFace
                        or face.row > bestFace.row
                        or (face.row == bestFace.row and face.apex > bestFace.apex)
                    then
                        bestFace = face
                    end
                end
            end

            if bestFace then
                -- A top surface draws in front of a wall face only when it lies farther south,
                -- or on the same row at an equal or greater pixel height.
                local topElev = topHit
                        and (topHit.platform and topHit.platform.elevation or Height.toPixels(topHit.apex))
                    or -math.huge
                local topInFront = topHit ~= nil
                    and (
                        topHit.row > bestFace.row
                        or (topHit.row == bestFace.row and topElev >= Height.toPixels(bestFace.apex))
                    )
                if not topInFront then
                    return {
                        col = col,
                        row = bestFace.row,
                        apex = bestFace.apex,
                        clusterId = bestFace.clusterId,
                        wallFace = bestFace,
                    }
                end
            end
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
    return MapCompiler.canCellReceiveTerrain(self.mapData, self.compiledMap, col, row, z)
end

---Return true if painting dual-grid vertex `(vx, vy)` at height `z` touches at least one receiving cell.
---@param vx integer
---@param vy integer
---@param z integer
---@return boolean
function MapQuery:canVertexReceiveTerrain(vx, vy, z)
    return MapCompiler.canVertexReceiveTerrain(self.mapData, self.compiledMap, vx, vy, z)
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
    self.platforms = platforms or {}
    self.width = mapData.width
    self.height = mapData.height
    self.tileWidth = mapData.tileWidth
    self.tileHeight = mapData.tileHeight
    self.topOverhangPx = compiledMap.topOverhangPx or 0
    return self
end

return MapQuery
