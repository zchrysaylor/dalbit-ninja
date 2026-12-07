---Single atlas registry for custom tilemaps.
---Maps semantic tile names (caps, walls, ground) and sticker IDs to `love.Image` and `love.Quad`s,
---and maps block `(type, variant)` pairs to their cap and wall tilesets.

---@class TileAtlasSet
---@field id string Unique tileset ID (e.g. `"cap.sod"`, `"wall.clay"`).
---@field order integer Stable numeric sort ID used as a batching tie-breaker.
---@field image love.Image Backing texture atlas.
---@field tileWidth integer Tile quad width in pixels.
---@field tileHeight integer Tile quad height in pixels.
---@field hasSouthLip boolean True when `capSW/capS/capSE/capVS` are transparent overhanging lips placed at `row + 1`.
---@field wallTuck integer Extra pixels to tuck the top wall row behind the south cap edge (e.g. 1 for caps with a 1px transparent bottom margin).
---@field isGrid? boolean When true, lazily resolves `"c<col>r<row>"` quads on demand against `image`.
---@field quads table<string, love.Quad> Semantic tile name -> quad.

---@class BlockMaterial
---@field capTileset string Cap tileset ID in `TileAtlas`.
---@field wallTileset string Wall tileset ID in `TileAtlas`.

---@class StickerDef
---@field id string Sticker sprite ID.
---@field tileset string Backing tileset ID.
---@field image love.Image Backing texture atlas.
---@field quad love.Quad Quad within `image`.
---@field width integer Drawn width in pixels.
---@field height integer Drawn height in pixels.

---@class tileAtlas
local tileAtlas = {}

local TILE_SIZE = 16

---@type table<string, TileAtlasSet>
local tilesets = {}
---@type table<string, table<integer, BlockMaterial>>
local materials = {}
---@type table<string, StickerDef>
local stickers = {}
---@type table<string, string>
local terrainTypes = {}
local nextTilesetOrder = 0
local initialized = false

---Build a `love.Image` for a 10x3 dual-grid band in `sourceData`, keying out its flat background color.
---Samples the background color dynamically from the band's `groundSE` top-left pixel (verified against `groundSW`)
---so recoloring `art/tiles/floor.png` never silently turns paint into opaque squares.
---@param sourceData love.ImageData
---@param colOffset integer 0-based column offset in tiles.
---@param rowOffset integer 0-based row offset in tiles.
---@param label string
---@return love.Image
local function buildColorKeyedTerrainImage(sourceData, colOffset, rowOffset, label)
    local bandW = 10 * TILE_SIZE
    local bandH = 3 * TILE_SIZE
    local srcX = colOffset * TILE_SIZE
    local srcY = rowOffset * TILE_SIZE
    local kr, kg, kb, ka = sourceData:getPixel(srcX, srcY)
    local kr2, kg2, kb2, ka2 = sourceData:getPixel(srcX + 2 * TILE_SIZE, srcY)
    local eps = 0.5 / 255
    assert(
        ka > 0.5
            and ka2 > 0.5
            and math.abs(kr - kr2) <= eps
            and math.abs(kg - kg2) <= eps
            and math.abs(kb - kb2) <= eps,
        string.format("Terrain band '%s' background key mismatch in art/tiles/floor.png", label)
    )

    local bandData = love.image.newImageData(bandW, bandH)
    bandData:paste(sourceData, 0, 0, srcX, srcY, bandW, bandH)
    bandData:mapPixel(function(_, _, r, g, b, a)
        if a > 0 and math.abs(r - kr) <= eps and math.abs(g - kg) <= eps and math.abs(b - kb) <= eps then
            return 0, 0, 0, 0
        end
        return r, g, b, a
    end)
    local img = love.graphics.newImage(bandData)
    img:setFilter("nearest", "nearest")
    return img
end

---Build a `TileAtlasSet` from a 1-based `(col, row)` coordinate map on a `GArt` key or `love.Image`.
---@param id string
---@param imageOrArtKey string|love.Image Key in `GArt` or direct `love.Image`.
---@param slots table<string, integer[]> Map of semantic tile name -> `{ col, row }` (1-based).
---@param opts? {tileWidth?: integer, tileHeight?: integer, marginX?: integer, marginY?: integer, hasSouthLip?: boolean, wallTuck?: integer, seamRegions?: table<string, integer[]>}
---@return TileAtlasSet
local function registerTileset(id, imageOrArtKey, slots, opts)
    opts = opts or {}
    local image
    if type(imageOrArtKey) == "string" then
        image = assert(GArt[imageOrArtKey], "Missing tileset image in GArt: " .. imageOrArtKey)
    else
        image = assert(imageOrArtKey, "Missing tileset image for: " .. id)
    end
    local imgW, imgH = image:getDimensions()
    local tileW = opts.tileWidth or TILE_SIZE
    local tileH = opts.tileHeight or TILE_SIZE
    local marginX = opts.marginX or 0
    local marginY = opts.marginY or 0

    local quads = {}
    for name, coord in pairs(slots) do
        local col, row = coord[1], coord[2]
        local px = marginX + (col - 1) * tileW
        local py = marginY + (row - 1) * tileH
        assert(
            px >= 0 and py >= 0 and px + tileW <= imgW and py + tileH <= imgH,
            string.format("Tile '%s' (%d,%d) out of bounds for tileset '%s' (%dx%d)", name, col, row, id, imgW, imgH)
        )
        quads[name] = love.graphics.newQuad(px, py, tileW, tileH, imgW, imgH)
    end

    -- Optional seam sub-quads specified as explicit pixel rectangles `{ x, y, w, h }`.
    if opts.seamRegions then
        for name, rect in pairs(opts.seamRegions) do
            local sx, sy, sw, sh = rect[1], rect[2], rect[3], rect[4]
            assert(
                sx >= 0 and sy >= 0 and sx + sw <= imgW and sy + sh <= imgH,
                string.format("Seam '%s' out of bounds for tileset '%s' (%dx%d)", name, id, imgW, imgH)
            )
            quads[name] = love.graphics.newQuad(sx, sy, sw, sh, imgW, imgH)
        end
    end

    nextTilesetOrder = nextTilesetOrder + 1
    local set = {
        id = id,
        order = nextTilesetOrder,
        image = image,
        tileWidth = tileW,
        tileHeight = tileH,
        hasSouthLip = opts.hasSouthLip == true,
        wallTuck = opts.wallTuck or 0,
        isGrid = opts.isGrid == true,
        quads = quads,
    }
    tilesets[id] = set
    return set
end

---Register a grid-indexed flat tile sheet whose quads are resolved lazily as `"c<col>r<row>"` (1-based).
---@param id string
---@param artKey string Key in `GArt`.
---@return TileAtlasSet
local function registerGridTileset(id, artKey)
    return registerTileset(id, artKey, {}, { isGrid = true })
end

---Register a dual-grid terrain tileset using a cropped 10x3 band image.
---@param terrainName string Public terrain ID (e.g. `"dirt"`, `"dirtDark"`, `"sand"`).
---@param image love.Image Backing 10x3 band image (color-keyed for transparent overlay).
---@return nil
local function registerDualGridTerrain(terrainName, image)
    local tilesetId = "terrain." .. terrainName
    registerTileset(tilesetId, image, {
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
    })
    terrainTypes[terrainName] = tilesetId
end

---Register a sticker referencing a named tile in an already-registered tileset.
---@param id string
---@param tilesetId string
---@param tileName string
---@return nil
local function registerSticker(id, tilesetId, tileName)
    local set = assert(tilesets[tilesetId], "Unknown sticker tileset: " .. tilesetId)
    local quad = assert(set.quads[tileName], "Unknown sticker tile '" .. tileName .. "' in " .. tilesetId)
    stickers[id] = {
        id = id,
        tileset = tilesetId,
        image = set.image,
        quad = quad,
        width = set.tileWidth,
        height = set.tileHeight,
    }
end

---Register all built-in tilesets, materials, and stickers once `GArt` is loaded.
---@return nil
local function ensureInitialized()
    if initialized then
        return
    end
    initialized = true

    -- Grass caps from art/tiles/field.png (light grass: rows 4..6, dark grass: rows 7..9).
    -- field.png leaves a 1px transparent bottom margin on its south edge, so `wallTuck = 1`
    -- lets the cliff wall sit seamlessly behind the overhanging grass edge.
    registerTileset("cap.sod", "tiles-field", {
        capNW = { 1, 4 },
        capN = { 2, 4 },
        capNE = { 3, 4 },
        capW = { 1, 5 },
        capX = { 2, 5 },
        capE = { 3, 5 },
        capSW = { 1, 6 },
        capS = { 2, 6 },
        capSE = { 3, 6 },
        -- Stage-2 concave inner corners
        capXcNW = { 4, 4 },
        capXcNE = { 5, 4 },
        capXcSW = { 4, 5 },
        capXcSE = { 5, 5 },
        -- Fallback 1-wide / 1-tall slots until dedicated grass strip art is authored
        capVN = { 2, 4 },
        capVX = { 2, 5 },
        capVS = { 2, 6 },
        capHW = { 1, 4 },
        capHX = { 2, 4 },
        capHE = { 3, 4 },
        capSolo = { 2, 4 },
    }, { wallTuck = 1 })

    registerTileset("cap.sodDark", "tiles-field", {
        capNW = { 1, 7 },
        capN = { 2, 7 },
        capNE = { 3, 7 },
        capW = { 1, 8 },
        capX = { 2, 8 },
        capE = { 3, 8 },
        capSW = { 1, 9 },
        capS = { 2, 9 },
        capSE = { 3, 9 },
        capXcNW = { 4, 7 },
        capXcNE = { 5, 7 },
        capXcSW = { 4, 8 },
        capXcSE = { 5, 8 },
        capVN = { 2, 7 },
        capVX = { 2, 8 },
        capVS = { 2, 9 },
        capHW = { 1, 7 },
        capHX = { 2, 7 },
        capHE = { 3, 7 },
        capSolo = { 2, 7 },
    }, { wallTuck = 1 })

    -- Clay/tan plateau caps and cliff walls from art/tiles/relief.png (rows 6..8)
    registerTileset("cap.clay", "tiles-relief", {
        capNW = { 2, 6 },
        capN = { 3, 6 },
        capNE = { 4, 6 },
        capW = { 2, 7 },
        capX = { 3, 7 },
        capE = { 4, 7 },
        capSW = { 2, 7 },
        capS = { 3, 7 },
        capSE = { 4, 7 },
        capXcNW = { 1, 9 },
        capXcNE = { 2, 9 },
        capXcSW = { 1, 10 },
        capXcSE = { 2, 10 },
        capVN = { 1, 6 },
        capVX = { 1, 7 },
        capVS = { 1, 7 },
        capHW = { 2, 6 },
        capHX = { 3, 6 },
        capHE = { 4, 6 },
        capSolo = { 1, 6 },
    })

    registerTileset("wall.clay", "tiles-relief", {
        -- relief.png has no dedicated 1-wide tall wall with both outlines; col 10 is the closest placeholder.
        wallV = { 10, 7 },
        wallW = { 5, 7 },
        wallX = { 6, 7 },
        wallE = { 7, 7 },
        wallVB = { 10, 8 },
        wallBW = { 5, 8 },
        wallBX = { 6, 8 },
        wallBE = { 7, 8 },
    })

    -- Snow/stone plateau caps and cliff walls from art/tiles/relief.png (rows 1..3)
    registerTileset("cap.stone", "tiles-relief", {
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
    })

    registerTileset("wall.stone", "tiles-relief", {
        wallV = { 10, 2 },
        wallW = { 5, 2 },
        wallX = { 6, 2 },
        wallE = { 7, 2 },
        wallVB = { 10, 3 },
        wallBW = { 5, 3 },
        wallBX = { 6, 3 },
        wallBE = { 7, 3 },
    })

    -- Transparent surface detail decals from art/tiles/floor-detail.png
    registerTileset("sticker.detail", "tiles-floor-detail", {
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
    })

    local detailStickers = {
        "twigs",
        "chips",
        "daisy",
        "specks",
        "stones",
        "sticks",
        "dirtPatch",
        "bone",
        "pebbles",
        "tuft1",
        "tuft2",
        "tuft3",
        "grassPatch",
        "leaves",
        "flowers",
        "sprout",
        "clover",
    }
    for i = 1, #detailStickers do
        local name = detailStickers[i]
        registerSticker(name, "sticker.detail", name)
    end

    -- Block materials: (type, variant) -> cap & wall tilesets
    materials["sod"] = {
        [1] = { capTileset = "cap.sod", wallTileset = "wall.clay" },
        [2] = { capTileset = "cap.sodDark", wallTileset = "wall.clay" },
    }
    materials["clay"] = {
        [1] = { capTileset = "cap.clay", wallTileset = "wall.clay" },
    }
    materials["stone"] = {
        [1] = { capTileset = "cap.stone", wallTileset = "wall.stone" },
    }

    -- Dual-grid terrain paint tilesets cropped once from art/tiles/floor.png (each 10x3 band samples its own
    -- flat background color dynamically; a dedicated alpha-backed paint sheet can drop in here later).
    local floorData = love.image.newImageData("art/tiles/floor.png")
    registerDualGridTerrain("dirt", buildColorKeyedTerrainImage(floorData, 0, 7, "dirt"))
    registerDualGridTerrain("dirtDark", buildColorKeyedTerrainImage(floorData, 11, 7, "dirtDark"))
    registerDualGridTerrain("sand", buildColorKeyedTerrainImage(floorData, 0, 0, "sand"))
    floorData:release()

    -- Grid-indexed flat layer sheets (registered after `cap.sod` in exact Pass-1 draw order: floor < nature < camp).
    registerGridTileset("tiles.floor", "tiles-floor")
    registerGridTileset("tiles.nature", "tiles-nature")
    registerGridTileset("tiles.camp", "tiles-camp")
end

---Return the registered `TileAtlasSet` for `tilesetId`.
---@param tilesetId string
---@return TileAtlasSet
function tileAtlas.getTileset(tilesetId)
    ensureInitialized()
    return assert(tilesets[tilesetId], "Unknown tileset: " .. tostring(tilesetId))
end

---Lazily resolve and cache a `"c<col>r<row>"` quad on a grid-indexed tileset.
---@param set TileAtlasSet
---@param tileName string
---@return love.Quad?
local function resolveGridQuad(set, tileName)
    if not set.isGrid or type(tileName) ~= "string" then
        return nil
    end
    local colStr, rowStr = tileName:match("^c(%d+)r(%d+)$")
    if not colStr then
        return nil
    end
    local col, row = tonumber(colStr), tonumber(rowStr)
    local imgW, imgH = set.image:getDimensions()
    local px = (col - 1) * set.tileWidth
    local py = (row - 1) * set.tileHeight
    if px < 0 or py < 0 or px + set.tileWidth > imgW or py + set.tileHeight > imgH then
        return nil
    end
    local quad = love.graphics.newQuad(px, py, set.tileWidth, set.tileHeight, imgW, imgH)
    set.quads[tileName] = quad
    return quad
end

---Return true if `tilesetId` defines a quad named `tileName`.
---@param tilesetId string
---@param tileName string
---@return boolean
function tileAtlas.hasQuad(tilesetId, tileName)
    local set = tileAtlas.getTileset(tilesetId)
    return (set.quads[tileName] or resolveGridQuad(set, tileName)) ~= nil
end

---Return the `Quad` and `Image` for `(tilesetId, tileName)`.
---@param tilesetId string
---@param tileName string
---@return love.Quad quad
---@return love.Image image
function tileAtlas.getQuad(tilesetId, tileName)
    local set = tileAtlas.getTileset(tilesetId)
    local quad = set.quads[tileName] or resolveGridQuad(set, tileName)
    assert(quad, string.format("Unknown tile '%s' in tileset '%s'", tostring(tileName), tostring(tilesetId)))
    return quad, set.image
end

---Return the `BlockMaterial` for `(blockType, variant)` (falling back to variant 1).
---@param blockType string
---@param variant? integer
---@return BlockMaterial
function tileAtlas.getMaterial(blockType, variant)
    ensureInitialized()
    local variants = assert(materials[blockType], "Unknown block material: " .. tostring(blockType))
    return variants[variant or 1] or variants[1]
end

---Return the `StickerDef` for `spriteId`.
---@param spriteId string
---@return StickerDef
function tileAtlas.getSticker(spriteId)
    ensureInitialized()
    return assert(stickers[spriteId], "Unknown sticker sprite: " .. tostring(spriteId))
end

---Return a deterministic list of all registered `(type, variant)` block materials for editor palettes.
---@return {type: string, variant: integer, label: string}[]
function tileAtlas.listMaterials()
    ensureInitialized()
    local typeNames = {}
    for name in pairs(materials) do
        typeNames[#typeNames + 1] = name
    end
    table.sort(typeNames)

    local list = {}
    for i = 1, #typeNames do
        local name = typeNames[i]
        local variants = materials[name]
        local variantNums = {}
        for v in pairs(variants) do
            variantNums[#variantNums + 1] = v
        end
        table.sort(variantNums)
        for vi = 1, #variantNums do
            local v = variantNums[vi]
            list[#list + 1] = {
                type = name,
                variant = v,
                label = v == 1 and name or (name .. ":" .. tostring(v)),
            }
        end
    end
    return list
end

---Return a sorted list of all registered sticker IDs for editor palettes.
---@return string[]
function tileAtlas.listStickers()
    ensureInitialized()
    local list = {}
    for id in pairs(stickers) do
        list[#list + 1] = id
    end
    table.sort(list)
    return list
end

---Return the registered dual-grid terrain tileset ID for `terrainType` (e.g. `"dirt"` -> `"terrain.dirt"`).
---@param terrainType string
---@return string tilesetId
function tileAtlas.getTerrainTileset(terrainType)
    ensureInitialized()
    return assert(terrainTypes[terrainType], "Unknown terrain type: " .. tostring(terrainType))
end

---Return a sorted list of all registered dual-grid terrain type IDs for editor palettes.
---@return string[]
function tileAtlas.listTerrainTypes()
    ensureInitialized()
    local list = {}
    for id in pairs(terrainTypes) do
        list[#list + 1] = id
    end
    table.sort(list)
    return list
end

---Compose a multi-tile `love.Image` by pasting 16x16 tiles from `sourceData` according to a 2D `{ col, row }` layout.
---@param sourceData love.ImageData
---@param layout integer[][][] Rows of `{ col, row }` (1-based) coordinates.
---@return love.Image
local function composeTilesImage(sourceData, layout)
    local rows = #layout
    local cols = #layout[1]
    local out = love.image.newImageData(cols * TILE_SIZE, rows * TILE_SIZE)
    for r = 1, rows do
        for c = 1, cols do
            local coord = layout[r][c]
            out:paste(
                sourceData,
                (c - 1) * TILE_SIZE,
                (r - 1) * TILE_SIZE,
                (coord[1] - 1) * TILE_SIZE,
                (coord[2] - 1) * TILE_SIZE,
                TILE_SIZE,
                TILE_SIZE
            )
        end
    end
    local img = love.graphics.newImage(out)
    img:setFilter("nearest", "nearest")
    return img
end

---Compose reusable bridge prop sprites from `art/tiles/water.png` into `artTable` (`GArt`).
---Called once during dependency setup so bridge Husk scantlings draw and mask in a single call.
---@param artTable table<string, love.Image>
---@return nil
function tileAtlas.populateBridgeSprites(artTable)
    local waterData = love.image.newImageData("art/tiles/water.png")
    -- 48x32 horizontal bridge (3x2 tiles): open east/west ends connect seamlessly to adjacent plateaus.
    artTable["bridge-wood-h"] = composeTilesImage(waterData, {
        { { 2, 13 }, { 2, 13 }, { 2, 13 } },
        { { 2, 15 }, { 2, 15 }, { 2, 15 } },
    })
    -- 32x48 vertical bridge (2x3 tiles): side rails on west/east, open north/south ends.
    artTable["bridge-wood-v"] = composeTilesImage(waterData, {
        { { 1, 14 }, { 3, 14 } },
        { { 1, 14 }, { 3, 14 } },
        { { 1, 15 }, { 3, 15 } },
    })
    waterData:release()
end

return tileAtlas
