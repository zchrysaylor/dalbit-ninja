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
    -- Fallback 1-wide / 1-tall slots until dedicated grass strip art is authored
    capVN = { 2, 1 },
    capVX = { 2, 2 },
    capVS = { 2, 3 },
    capHW = { 1, 1 },
    capHX = { 2, 1 },
    capHE = { 3, 1 },
    capSolo = { 2, 1 },
}

local RELIEF_CAP_TEMPLATE = {
    capNW = { 2, 1 },
    capN = { 3, 1 },
    capNE = { 4, 1 },
    capW = { 2, 2 },
    capX = { 3, 2 },
    capE = { 4, 2 },
    capSW = { 2, 2 },
    capS = { 3, 2 },
    capSE = { 4, 2 },
    capXcNW = { 1, 4 },
    capXcNE = { 2, 4 },
    capXcSW = { 1, 5 },
    capXcSE = { 2, 5 },
    capVN = { 1, 1 },
    capVX = { 1, 2 },
    capVS = { 1, 2 },
    capHW = { 2, 1 },
    capHX = { 3, 1 },
    capHE = { 4, 1 },
    capSolo = { 1, 1 },
}

local RELIEF_WALL_TEMPLATE = {
    -- relief.png has no dedicated 1-wide tall wall with both outlines; col 10 is the closest placeholder.
    wallV = { 10, 1 },
    wallW = { 5, 1 },
    wallX = { 6, 1 },
    wallE = { 7, 1 },
    wallVB = { 10, 2 },
    wallBW = { 5, 2 },
    wallBX = { 6, 2 },
    wallBE = { 7, 2 },
}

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
        -- field.png leaves a 1px transparent bottom margin on its south edge, so `wallTuck = 1`
        -- lets the cliff wall sit seamlessly behind the overhanging grass edge.
        {
            id = "cap.sod",
            artKey = "tiles-field",
            template = "fieldCap",
            colOffset = 0,
            rowOffset = 3,
            opts = { wallTuck = 1 },
        },
        {
            id = "cap.sodDark",
            artKey = "tiles-field",
            template = "fieldCap",
            colOffset = 0,
            rowOffset = 6,
            opts = { wallTuck = 1 },
        },
        -- Clay/tan plateau caps and cliff walls from art/tiles/relief.png
        {
            id = "cap.clay",
            artKey = "tiles-relief",
            template = "reliefCap",
            colOffset = 0,
            rowOffset = 5,
        },
        {
            id = "wall.clay",
            artKey = "tiles-relief",
            template = "reliefWall",
            colOffset = 0,
            rowOffset = 6,
        },
        -- Snow/stone plateau caps and cliff walls from art/tiles/relief.png
        {
            id = "cap.stone",
            artKey = "tiles-relief",
            template = "reliefCap",
            colOffset = 0,
            rowOffset = 0,
        },
        {
            id = "wall.stone",
            artKey = "tiles-relief",
            template = "reliefWall",
            colOffset = 0,
            rowOffset = 1,
        },
        -- Transparent surface detail decals from art/tiles/floor-detail.png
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

    ---Dual-grid terrain paint bands cropped once from `art/tiles/floor.png`.
    terrainSourcePath = "art/tiles/floor.png",
    terrainBands = {
        { id = "dirt", colOffset = 0, rowOffset = 7 },
        { id = "dirtDark", colOffset = 11, rowOffset = 7 },
        { id = "sand", colOffset = 0, rowOffset = 0 },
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
    },
}
