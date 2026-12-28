---Declarative tileset, material, sticker, and dual-grid terrain definitions for `tileAtlas`.
---Reusable slot templates eliminate repetitive 20-key cap and 8-key wall coordinate tables.

local FIELD_CAP_TEMPLATE = {
    capNW = { 1, 1 },
    capN = { 2, 1 },
    capNE = { 3, 1 },
    capW = { 1, 2 },
    capX = { 2, 2 },
    capE = { 3, 2 },
    capSW = { 1, 3 },
    capS = { 2, 3 },
    capSE = { 3, 3 },
    -- Stage-2 concave inner corners
    capXcNW = { 4, 1 },
    capXcNE = { 5, 1 },
    capXcSW = { 4, 2 },
    capXcSE = { 5, 2 },
    -- Narrow cuts of the same grass edges and fringe.
    capVN = { 7, 1 },
    capVX = { 7, 2 },
    capVS = { 7, 3 },
    capHW = { 4, 3 },
    capHX = { 5, 3 },
    capHE = { 6, 3 },
    capSolo = { 6, 1 },
}

local RELIEF_CAP_TEMPLATE = {
    capNW = { 2, 1 },
    capN = { 3, 1 },
    capNE = { 4, 1 },
    capW = { 2, 2 },
    capX = { 3, 2 },
    capE = { 4, 2 },
    -- Front rims and narrow walls packed by TileAtlas.loadRelief.
    capSW = { 14, 2 },
    capS = { 15, 2 },
    capSE = { 16, 2 },
    capXcNW = { 1, 4 },
    capXcNE = { 2, 4 },
    capXcSW = { 1, 5 },
    capXcSE = { 2, 5 },
    capVN = { 1, 1 },
    capVX = { 1, 2 },
    capVS = { 13, 2 },
    capHW = { 14, 1 },
    capHX = { 15, 1 },
    capHE = { 16, 1 },
    capSolo = { 13, 1 },
}

local RELIEF_WALL_TEMPLATE = {
    wallV = { 17, 1 },
    wallW = { 5, 1 },
    wallX = { 6, 1 },
    wallE = { 7, 1 },
    wallVB = { 17, 2 },
    wallBW = { 5, 2 },
    wallBX = { 6, 2 },
    wallBE = { 7, 2 },
}

---The four capXc tiles form a 2x2 square in both Ninja Adventure sheets.
---@param x integer
---@param y integer
---@param wallTuck? integer
---@return {wallTuck?: integer, seamRegions: table<string, integer[]>}
local function capCuts(x, y, wallTuck)
    return {
        wallTuck = wallTuck,
        seamRegions = {
            turnNW = { x, y, 8, 8 },
            turnNE = { x + 24, y, 8, 8 },
            turnSW = { x, y + 24, 8, 8 },
            turnSE = { x + 24, y + 24, 8, 8 },
        },
    }
end

---Top-clipped wall slices tuck behind the 4px grass fringe at every step height
---(4px slice / clip 12 for even drops, 12px slice / clip 4 for odd drops).
---`wallInset` matches the normal wall face to back inset steps against taller cliffs.
---@param y integer
---@return {seamRegions: table<string, integer[]>}
local function wallCuts(y)
    return {
        seamRegions = {
            wallTV = { 256, y + 12, 16, 4 },
            wallTW = { 64, y + 12, 16, 4 },
            wallTX = { 80, y + 12, 16, 4 },
            wallTE = { 96, y + 12, 16, 4 },
            wallMV = { 256, y + 4, 16, 12 },
            wallMW = { 64, y + 4, 16, 12 },
            wallMX = { 80, y + 4, 16, 12 },
            wallME = { 96, y + 4, 16, 12 },
            wallMBV = { 256, y + 20, 16, 12 },
            wallMBW = { 64, y + 20, 16, 12 },
            wallMBX = { 80, y + 20, 16, 12 },
            wallMBE = { 96, y + 20, 16, 12 },
            wallInset = { 80, y, 8, 8 },
        },
    }
end

local DUAL_GRID_TERRAIN_TEMPLATE = {
    groundSE = { 1, 1 },
    groundS = { 2, 1 },
    groundSW = { 3, 1 },
    groundE = { 1, 2 },
    groundX = { 2, 2 },
    groundW = { 3, 2 },
    groundNE = { 1, 3 },
    groundN = { 2, 3 },
    groundNW = { 3, 3 },
    groundCoSE = { 6, 2 },
    groundCoSW = { 7, 2 },
    groundCoNE = { 6, 3 },
    groundCoNW = { 7, 3 },
    groundDiNW = { 10, 1 },
    groundDiNE = { 10, 2 },
}

local DETAIL_STICKER_SLOTS = {
    twigs = { 1, 1 },
    chips = { 2, 1 },
    daisy = { 3, 1 },
    specks = { 4, 1 },
    stones = { 5, 1 },
    sticks = { 8, 1 },
    dirtPatch = { 10, 1 },
    bone = { 15, 1 },
    pebbles = { 1, 2 },
    tuft1 = { 1, 3 },
    tuft2 = { 2, 3 },
    tuft3 = { 3, 3 },
    grassPatch = { 4, 3 },
    leaves = { 5, 3 },
    flowers = { 6, 3 },
    sprout = { 7, 3 },
    clover = { 8, 3 },
}

return {
    templates = {
        fieldCap = FIELD_CAP_TEMPLATE,
        reliefCap = RELIEF_CAP_TEMPLATE,
        reliefWall = RELIEF_WALL_TEMPLATE,
        dualGridTerrain = DUAL_GRID_TERRAIN_TEMPLATE,
    },

    ---Ordered tileset registrations (registration order establishes `TileAtlasSet.order` tie-break rank).
    tilesets = {
        -- Grass caps from art/tiles/field.png (light grass: rows 4..6, dark grass: rows 7..9).
        -- The 4px bottom grass fringe overhangs the wall shoulder just like clay/stone rims.
        {
            id = "cap.sod",
            artKey = "tiles-field",
            template = "fieldCap",
            colOffset = 0,
            rowOffset = 3,
            opts = capCuts(48, 48, 4),
        },
        {
            id = "cap.sodDark",
            artKey = "tiles-field",
            template = "fieldCap",
            colOffset = 0,
            rowOffset = 6,
            opts = capCuts(48, 96, 4),
        },
        {
            id = "cap.clay",
            artKey = "tiles-relief",
            template = "reliefCap",
            colOffset = 0,
            rowOffset = 5,
            opts = capCuts(0, 128),
        },
        {
            id = "wall.clay",
            artKey = "tiles-relief",
            template = "reliefWall",
            colOffset = 0,
            rowOffset = 6,
            opts = wallCuts(96),
        },
        {
            id = "cap.stone",
            artKey = "tiles-relief",
            template = "reliefCap",
            colOffset = 0,
            rowOffset = 0,
            opts = capCuts(0, 48),
        },
        {
            id = "wall.stone",
            artKey = "tiles-relief",
            template = "reliefWall",
            colOffset = 0,
            rowOffset = 1,
            opts = wallCuts(16),
        },
        {
            id = "sticker.detail",
            artKey = "tiles-floor-detail",
            slots = DETAIL_STICKER_SLOTS,
            registerAllAsStickers = true,
        },
    },

    ---Block materials: `(type, variant) -> { capTileset, wallTileset }`.
    materials = {
        sod = {
            [1] = { capTileset = "cap.sod", wallTileset = "wall.clay" },
            [2] = { capTileset = "cap.sodDark", wallTileset = "wall.clay" },
        },
        clay = {
            [1] = { capTileset = "cap.clay", wallTileset = "wall.clay" },
        },
        stone = {
            [1] = { capTileset = "cap.stone", wallTileset = "wall.stone" },
        },
    },

    ---Dual-grid terrain paint bands cropped once from each band's source sheet (defaults to `terrainSourcePath`).
    terrainSourcePath = "art/tiles/floor.png",
    terrainBands = {
        { id = "dirt", colOffset = 0, rowOffset = 7 },
        { id = "dirtDark", colOffset = 11, rowOffset = 7 },
        { id = "sand", colOffset = 0, rowOffset = 0 },
        {
            id = "water",
            sourcePath = "art/tiles/water.png",
            colOffset = 0,
            rowOffset = 6,
            field = { id = "water", recede = 4, triangleCorners = true },
        },
        {
            id = "deepWater",
            sourcePath = "art/tiles/water.png",
            colOffset = 0,
            rowOffset = 6,
            colorRemap = {
                -- Shift water colors one step deeper in `art/apollo-joseon-64.gpl` sky ramp.
                ["#a4dddb"] = "#6cc0cd",
                ["#6cc0cd"] = "#339ab8",
            },
            field = { id = "deepWater", recede = 6, triangleCorners = true },
        },
        { id = "ice", colOffset = 0, rowOffset = 21, field = { id = "ice", recede = 2, triangleCorners = true } },
    },

    ---Grid-indexed flat layer sheets (registered after `cap.sod` in exact Pass-1 draw order: floor < nature < camp).
    gridTilesets = {
        { id = "tiles.floor", artKey = "tiles-floor" },
        { id = "tiles.nature", artKey = "tiles-nature" },
        { id = "tiles.camp", artKey = "tiles-camp" },
        { id = "tiles.hanokBridge", artKey = "hanok-bridge" },
        { id = "tiles.hanok", artKey = "hanok-trim" },
        { id = "tiles.hanokShaft", artKey = "hanok-shaft" },
        { id = "tiles.hanokTower", artKey = "hanok-tower" },
        { id = "tiles.hanokGrounds", artKey = "hanok-grounds" },
        { id = "tiles.hanokLibrary", artKey = "hanok-library" },
        { id = "tiles.hanokLofts", artKey = "hanok-lofts" },
        { id = "tiles.landings", artKey = "hanok-landings" },
        { id = "tiles.giwaCourtyard", artKey = "joseon-giwa-courtyard" },
        { id = "tiles.giwaExteriors", artKey = "joseon-giwa-exteriors" },
        { id = "tiles.giwaExteriorsSoft", artKey = "joseon-giwa-exteriors-soft" },
        { id = "tiles.giwaInteriors", artKey = "joseon-giwa-interiors" },
        { id = "tiles.giwaInteriorKit", artKey = "joseon-giwa-interior-kit" },
        { id = "tiles.joseonExteriors", artKey = "joseon-exteriors" },
        { id = "tiles.joseonFurniture", artKey = "joseon-furniture" },
        { id = "tiles.joseonProps", artKey = "joseon-props" },
        { id = "tiles.joseonRooms", artKey = "joseon-rooms" },
        { id = "tiles.joseonTown", artKey = "joseon-town" },
        { id = "tiles.joseonLandmarks", artKey = "joseon-landmarks" },
    },
}
