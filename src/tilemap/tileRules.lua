---Shared autotile classification rules used by both the map tile builder and editor previews.
---Keeping all cap, wall, step-backing, and dual-grid terrain rules here guarantees preview == commit
---(`stepBacking` queries `mapGeometry` and `TileAtlas` to match taller walls behind inset steps).

local grid = require("src.tilemap.grid")
local mapGeometry = require("src.tilemap.mapGeometry")

---@class tileRules
local tileRules = {}

---4-bit cardinal mask (N=1, E=2, S=4, W=8) -> stage-1 cap tile name.
---@type table<integer, string>
tileRules.CAP_MASK_NAMES = {
    [0] = "capSolo",
    [1] = "capVS",
    [2] = "capHW",
    [3] = "capSW",
    [4] = "capVN",
    [5] = "capVX",
    [6] = "capNW",
    [7] = "capW",
    [8] = "capHE",
    [9] = "capSE",
    [10] = "capHX",
    [11] = "capS",
    [12] = "capNE",
    [13] = "capE",
    [14] = "capN",
    [15] = "capX",
}

---Dual-grid 4-bit corner mask (SE=1, SW=2, NW=4, NE=8) -> semantic ground tile name.
---@type table<integer, string>
tileRules.TERRAIN_MASK_NAMES = {
    [1] = "groundSE",
    [2] = "groundSW",
    [3] = "groundS",
    [4] = "groundNW",
    [5] = "groundDiNW",
    [6] = "groundW",
    [7] = "groundCoNE",
    [8] = "groundNE",
    [9] = "groundE",
    [10] = "groundDiNE",
    [11] = "groundCoNW",
    [12] = "groundN",
    [13] = "groundCoSW",
    [14] = "groundCoSE",
    [15] = "groundX",
}

-- Quarter cuts of the pack's four inner corners let a single tile turn
-- more than once, or turn on the inside while keeping an outside edge.
local CORNERS = {
    { tile = "capXcNW", id = "turnNW", dx = -1, dy = -1, x = 0, y = 0 },
    { tile = "capXcNE", id = "turnNE", dx = 1, dy = -1, x = 0.5, y = 0 },
    { tile = "capXcSW", id = "turnSW", dx = -1, dy = 1, x = 0, y = 0.5 },
    { tile = "capXcSE", id = "turnSE", dx = 1, dy = 1, x = 0.5, y = 0.5 },
}
local NO_CUTS = {}

---Choose the cap and any additional inside corners at (c, r).
---Returned corner entries and empty lists are shared read-only tables.
---@param capLookup table<integer, table<integer, boolean>>
---@param capSet TileAtlasSet
---@param c integer
---@param r integer
---@param southLip? boolean A synthetic south lip extends this cap.
---@return string
---@return {id: string, x: number, y: number}[]
function tileRules.classifyCapTile(capLookup, capSet, c, r, southLip)
    local north = grid.contains(capLookup, c, r - 1)
    local east = grid.contains(capLookup, c + 1, r)
    local south = southLip or grid.contains(capLookup, c, r + 1)
    local west = grid.contains(capLookup, c - 1, r)
    local mask = (north and 1 or 0) + (east and 2 or 0) + (south and 4 or 0) + (west and 8 or 0)
    local id = tileRules.CAP_MASK_NAMES[mask]
    local cuts
    for _, corner in ipairs(CORNERS) do
        local vertical = (corner.dy < 0 and north) or (corner.dy > 0 and south)
        local horizontal = (corner.dx < 0 and west) or (corner.dx > 0 and east)
        if vertical and horizontal and not grid.contains(capLookup, c + corner.dx, r + corner.dy) then
            if id == "capX" and capSet.quads[corner.tile] then
                id = corner.tile
            elseif capSet.quads[corner.id] then
                cuts = cuts or {}
                cuts[#cuts + 1] = corner
            end
        end
    end
    return id, cuts or NO_CUTS
end

---Continue a taller wall behind an inset step's rounded top corners (and grass's
---1px top tuft margin) so ground never peeks through the join.
---@param map MapData
---@param capLookup table<integer, table<integer, boolean>>
---@param capSet TileAtlasSet
---@param c integer
---@param r integer
---@param apex integer
---@return {tileset: string, x: number, y: number}[]
function tileRules.stepBacking(map, capLookup, capSet, c, r, apex)
    if grid.contains(capLookup, c, r - 1) then
        return NO_CUTS
    end
    local _, above = mapGeometry.isCoveredAbove(map, c, r - 1, apex)
    if not above then
        return NO_CUTS
    end
    local wall = TileAtlas.getMaterial(above.type, above.variant).wallTileset
    -- Grass caps (the only tilesets with wallTuck > 0) also leave a 1px transparent top
    -- tuft margin at y = 0, so interior step cells need top-row wall backing as well.
    local hasTopTuftMargin = capSet.wallTuck > 0
    local cuts = {}
    for dx = -1, 1, 2 do
        local edge = not grid.contains(capLookup, c + dx, r)
        if (edge or hasTopTuftMargin) and mapGeometry.isCoveredAbove(map, c + dx, r - 1, apex) then
            local x = dx == -1 and 0 or 0.5
            cuts[#cuts + 1] = { tileset = wall, x = x, y = 0 }
        end
    end
    return cuts
end

---Choose the wall cut and side edges based on left/right face neighbors.
---@param isBottom boolean
---@param hasLeft boolean
---@param hasRight boolean
---@param clipTop? integer Pixels clipped off the top of this wall row (0, 4, or 12).
---@return string
function tileRules.classifyWallTile(isBottom, hasLeft, hasRight, clipTop)
    local clip = clipTop or 0
    local edge = hasLeft and (hasRight and "X" or "E") or (hasRight and "W" or "V")
    if clip == 0 then
        if isBottom and edge == "V" then
            return "wallVB"
        end
        return (isBottom and "wallB" or "wall") .. edge
    end
    local prefix = isBottom and "wallMB" or (clip >= 8 and "wallT" or "wallM")
    return prefix .. edge
end

---Compute the number of bottom-anchored wall rows and top-row clip for a cliff drop.
---With a 4px grass tuck on 8px step heights, odd drops clip 4px (12px slice) and even
---drops clip 12px (4px slice) so the wall never shows above the grass cap.
---@param dropPx number
---@param tileH integer
---@param wallTuck integer
---@return integer wallRows
---@return integer clipTop
function tileRules.computeWallMetrics(dropPx, tileH, wallTuck)
    local rows = math.ceil((dropPx + wallTuck) / tileH)
    local clip = wallTuck > 0 and rows * tileH - dropPx - wallTuck or 0
    assert(
        clip == 0 or clip == 4 or (clip == 12 and rows > 1),
        string.format(
            "Unsupported clipped wall slice (dropPx=%s, tileH=%d, wallTuck=%d, clip=%s)",
            dropPx,
            tileH,
            wallTuck,
            clip
        )
    )
    return rows, clip
end

---Resolve a non-zero dual-grid corner mask (`SE=1, SW=2, NW=4, NE=8`) into 1 or 2 tile names for `tilesetId`.
---Automatically falls back to two opposite corner quads if the tileset lacks diagonal saddle art.
---@param mask integer 1..15
---@param tilesetId string
---@return string[] tileIds
function tileRules.classifyTerrainMask(mask, tilesetId)
    local primary = tileRules.TERRAIN_MASK_NAMES[mask]
    if not primary then
        return {}
    end
    if TileAtlas.hasQuad(tilesetId, primary) then
        return { primary }
    end
    if mask == 5 then
        return { "groundSE", "groundNW" }
    elseif mask == 10 then
        return { "groundSW", "groundNE" }
    end
    return {}
end

return tileRules
