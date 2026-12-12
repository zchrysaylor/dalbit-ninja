---Shared autotile classification rules used by both the map tile builder and editor previews.
---Keeping all cap, wall, and dual-grid terrain bitmask rules here guarantees preview == commit.

local grid = require("src.tilemap.grid")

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

---Choose the stage-1/stage-2 cap tile ID for cell `(c, r)` inside `capLookup`.
---Resolves concave inner corners (`capXcNW/NE/SW/SE`) when all 4 cardinal neighbors are present
---and a diagonal neighbor is missing.
---@param capLookup table<integer, table<integer, boolean>>
---@param capSet TileAtlasSet
---@param c integer
---@param r integer
---@param southLip? boolean A synthetic south lip extends this cap.
---@return string
function tileRules.classifyCapTile(capLookup, capSet, c, r, southLip)
    local mask = 0
    if grid.contains(capLookup, c, r - 1) then
        mask = mask + 1
    end
    if grid.contains(capLookup, c + 1, r) then
        mask = mask + 2
    end
    if southLip or grid.contains(capLookup, c, r + 1) then
        mask = mask + 4
    end
    if grid.contains(capLookup, c - 1, r) then
        mask = mask + 8
    end
    if mask == 15 then
        if not grid.contains(capLookup, c - 1, r - 1) and capSet.quads.capXcNW then
            return "capXcNW"
        elseif not grid.contains(capLookup, c + 1, r - 1) and capSet.quads.capXcNE then
            return "capXcNE"
        elseif not grid.contains(capLookup, c - 1, r + 1) and capSet.quads.capXcSW then
            return "capXcSW"
        elseif not grid.contains(capLookup, c + 1, r + 1) and capSet.quads.capXcSE then
            return "capXcSE"
        end
    end
    return tileRules.CAP_MASK_NAMES[mask]
end

---Choose the semantic wall tile name for a body or bottom row based on left/right face neighbors.
---@param isBottom boolean
---@param hasLeft boolean
---@param hasRight boolean
---@return string
function tileRules.classifyWallTile(isBottom, hasLeft, hasRight)
    if isBottom then
        if hasLeft and hasRight then
            return "wallBX"
        elseif hasRight then
            return "wallBW"
        elseif hasLeft then
            return "wallBE"
        end
        return "wallVB"
    end

    if hasLeft and hasRight then
        return "wallX"
    elseif hasRight then
        return "wallW"
    elseif hasLeft then
        return "wallE"
    end
    return "wallV"
end

---Compute the number of bottom-anchored wall rows and applied wall tuck for a cliff drop.
---`wallTuck` only applies when the cap cell has a north neighbor (square top corners on south-edge tile).
---@param dropPx number
---@param tileH integer
---@param hasNorthNeighbor boolean
---@param wallTuck integer
---@return integer wallRows
---@return integer appliedTuck
function tileRules.computeWallMetrics(dropPx, tileH, hasNorthNeighbor, wallTuck)
    local tuck = hasNorthNeighbor and (wallTuck or 0) or 0
    local wallRows = math.ceil((dropPx + tuck) / tileH)
    return wallRows, tuck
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
