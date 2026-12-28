---Single atlas registry for custom tilemaps.
---Loads declarative tileset, material, sticker, and dual-grid terrain definitions from `tileAtlasDefs.lua`
---when `tileAtlas.init()` is called during dependency setup (after `GArt` is loaded).

local tileAtlasDefs = require("src.tilemap.tileAtlasDefs")

---@class TileAtlasSet
---@field id string Unique tileset ID (e.g. `"cap.sod"`, `"wall.clay"`).
---@field order integer Stable numeric sort ID used as a batching tie-breaker.
---@field image love.Image Backing texture atlas.
---@field tileWidth integer Tile quad width in pixels.
---@field tileHeight integer Tile quad height in pixels.
---@field hasSouthLip boolean True when `capSW/capS/capSE/capVS` are transparent overhanging lips placed at `row + 1`.
---@field wallTuck integer Overlap behind a cap's front fringe in pixels (4 for grass, 0 for solid rims).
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
---@type table<string, TerrainFieldProfile>
local terrainFieldProfiles = {}
local nextTilesetOrder = 0
local initialized = false

---Ninja Adventure packs the front rim and a short wall into one tile.
---Keep its exact colors and split them once so even an 8px step has a rim.
---@return love.Image
function tileAtlas.loadRelief()
    local src = love.image.newImageData("art/tiles/relief.png")
    local atlas = src:clone() --[[@as love.ImageData]]
    for _, y in ipairs({ 0, 80 }) do -- stone, clay
        -- Empty columns 13..16: single, left, middle, right. Keep the top
        -- outline for shallow strips and use the plain fill for deeper caps.
        atlas:paste(src, 192, y, 0, y, 64, 8)
        atlas:paste(src, 192, y + 8, 0, y + 29, 64, 8)
        atlas:paste(src, 192, y + 16, 0, y + 21, 64, 16)

        -- Column 17: both outside edges of the tall face and the single foot.
        atlas:paste(src, 256, y + 16, 64, y + 16, 8, 28)
        atlas:paste(src, 264, y + 16, 104, y + 16, 8, 28)
        atlas:paste(src, 256, y + 44, 0, y + 44, 16, 4)
        -- The tall left foot shares two stray pixels with the next row.
        atlas:paste(src, 64, y + 47, 16, y + 47, 2, 1)
    end
    return love.graphics.newImage(atlas)
end

---Shift every `{ col, row }` coordinate in `template` by `(colOffset, rowOffset)`.
---@param template table<string, integer[]>
---@param colOffset integer
---@param rowOffset integer
---@return table<string, integer[]>
local function offsetSlots(template, colOffset, rowOffset)
    local out = {}
    for name, coord in pairs(template) do
        out[name] = { coord[1] + colOffset, coord[2] + rowOffset }
    end
    return out
end

---Parse a `#rrggbb` (or `rrggbb`) palette color into normalized `[0, 1]` RGB components.
---@param hex string
---@return number r
---@return number g
---@return number b
local function parseHexColor(hex)
    local r, g, b = tostring(hex):match("^#?(%x%x)(%x%x)(%x%x)$")
    assert(r and g and b, "Invalid palette color: " .. tostring(hex))
    return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

---Compile a `colorRemap` table (`["#old"] = "#new"`) into normalized replacement pairs.
---@param colorRemap? table<string, string>
---@return {srcR: number, srcG: number, srcB: number, dstR: number, dstG: number, dstB: number}[]
local function parseColorRemap(colorRemap)
    local entries = {}
    if not colorRemap then
        return entries
    end
    for from, to in pairs(colorRemap) do
        local sr, sg, sb = parseHexColor(from)
        local dr, dg, db = parseHexColor(to)
        entries[#entries + 1] = { srcR = sr, srcG = sg, srcB = sb, dstR = dr, dstG = dg, dstB = db }
    end
    table.sort(entries, function(a, b)
        if a.srcR ~= b.srcR then
            return a.srcR < b.srcR
        end
        if a.srcG ~= b.srcG then
            return a.srcG < b.srcG
        end
        return a.srcB < b.srcB
    end)
    return entries
end

---Build a `love.Image` for a 10x3 dual-grid band in `sourceData`, keying out its flat background color.
---Samples the background color dynamically from the band's `groundSE` top-left pixel (verified against `groundSW`)
---so recoloring a terrain sheet never silently turns paint into opaque squares. An optional `colorRemap`
---shifts palette colors (e.g. shallow-water cyan to deeper blue) without touching the source art.
---@param sourceData love.ImageData
---@param colOffset integer 0-based column offset in tiles.
---@param rowOffset integer 0-based row offset in tiles.
---@param label string
---@param sourcePath string Source sheet path for error messages.
---@param colorRemap? table<string, string> Optional `["#from"] = "#to"` palette color replacements.
---@return love.Image
local function buildColorKeyedTerrainImage(sourceData, colOffset, rowOffset, label, sourcePath, colorRemap)
    local bandW = 10 * TILE_SIZE
    local bandH = 3 * TILE_SIZE
    local srcX = colOffset * TILE_SIZE
    local srcY = rowOffset * TILE_SIZE
    local kr, kg, kb, ka = sourceData:getPixel(srcX, srcY)
    local kr2, kg2, kb2, ka2 = sourceData:getPixel(srcX + 2 * TILE_SIZE, srcY)
    local eps = 0.5 / 255
    assert(
        ka > 0.5 and ka2 > 0.5 and math.abs(kr - kr2) <= eps and math.abs(kg - kg2) <= eps and math.abs(kb - kb2) <= eps,
        string.format("Terrain band '%s' background key mismatch in %s", label, sourcePath)
    )

    local remap = parseColorRemap(colorRemap)
    local function remapped(r, g, b)
        for i = 1, #remap do
            local entry = remap[i]
            if
                math.abs(r - entry.srcR) <= eps
                and math.abs(g - entry.srcG) <= eps
                and math.abs(b - entry.srcB) <= eps
            then
                return entry.dstR, entry.dstG, entry.dstB
            end
        end
        return r, g, b
    end

    local bandData = love.image.newImageData(bandW, bandH)
    bandData:paste(sourceData, 0, 0, srcX, srcY, bandW, bandH)
    bandData:mapPixel(function(_, _, r, g, b, a)
        if a <= 0 then
            return 0, 0, 0, 0
        end
        if math.abs(r - kr) <= eps and math.abs(g - kg) <= eps and math.abs(b - kb) <= eps then
            return 0, 0, 0, 0
        end
        local nr, ng, nb = remapped(r, g, b)
        return nr, ng, nb, a
    end)
    local img = love.graphics.newImage(bandData)
    bandData:release()
    img:setFilter("nearest", "nearest")
    return img
end

---Build a `TileAtlasSet` from a 1-based `(col, row)` coordinate map on a `GArt` key or `love.Image`.
---@param id string
---@param imageOrArtKey string|love.Image Key in `GArt` or direct `love.Image`.
---@param slots table<string, integer[]> Map of semantic tile name -> `{ col, row }` (1-based).
---@param opts? {tileWidth?: integer, tileHeight?: integer, marginX?: integer, marginY?: integer, hasSouthLip?: boolean, wallTuck?: integer, isGrid?: boolean, seamRegions?: table<string, integer[]>}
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

---Populate all tilesets, block materials, stickers, dual-grid terrain bands, and flat grid sheets
---from `tileAtlasDefs`. Must be called once from `src/deps.lua` after `GArt` is loaded.
---@return nil
function tileAtlas.init()
    if initialized then
        return
    end
    initialized = true

    local templates = tileAtlasDefs.templates

    for i = 1, #tileAtlasDefs.tilesets do
        local def = tileAtlasDefs.tilesets[i]
        local slots
        if def.template then
            local tmpl = assert(templates[def.template], "Unknown tileset template: " .. tostring(def.template))
            slots = offsetSlots(tmpl, def.colOffset or 0, def.rowOffset or 0)
        else
            slots = assert(def.slots, "Tileset def requires 'template' or 'slots': " .. def.id)
        end
        registerTileset(def.id, def.artKey, slots, def.opts)

        if def.registerAllAsStickers then
            local names = Util.sortedKeys(slots)
            for ni = 1, #names do
                registerSticker(names[ni], def.id, names[ni])
            end
        end
    end

    for blockType, variants in pairs(tileAtlasDefs.materials) do
        materials[blockType] = {}
        for variant, mat in pairs(variants) do
            materials[blockType][variant] = {
                capTileset = mat.capTileset,
                wallTileset = mat.wallTileset,
            }
        end
    end

    local terrainTemplate = assert(templates.dualGridTerrain, "Missing dualGridTerrain template")

    local sourceDataCache = {}
    for i = 1, #tileAtlasDefs.terrainBands do
        local band = tileAtlasDefs.terrainBands[i]
        local sourcePath = band.sourcePath or tileAtlasDefs.terrainSourcePath
        local sourceData = sourceDataCache[sourcePath]
        if not sourceData then
            sourceData = love.image.newImageData(sourcePath)
            sourceDataCache[sourcePath] = sourceData
        end
        local image = buildColorKeyedTerrainImage(
            sourceData,
            band.colOffset,
            band.rowOffset,
            band.id,
            sourcePath,
            band.colorRemap
        )
        local tilesetId = "terrain." .. band.id
        registerTileset(tilesetId, image, terrainTemplate)
        terrainTypes[band.id] = tilesetId
        if band.field then
            terrainFieldProfiles[band.id] = band.field
        end
    end
    for _, sourceData in pairs(sourceDataCache) do
        sourceData:release()
    end

    for i = 1, #tileAtlasDefs.gridTilesets do
        local def = tileAtlasDefs.gridTilesets[i]
        registerTileset(def.id, def.artKey, {}, { isGrid = true })
    end
end

---Return the registered `TileAtlasSet` for `tilesetId`.
---@param tilesetId string
---@return TileAtlasSet
function tileAtlas.getTileset(tilesetId)
    assert(initialized, "TileAtlas.init() must be called before querying tilesets")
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
    assert(initialized, "TileAtlas.init() must be called before querying materials")
    local variants = assert(materials[blockType], "Unknown block material: " .. tostring(blockType))
    return variants[variant or 1] or variants[1]
end

---Return the `StickerDef` for `spriteId`.
---@param spriteId string
---@return StickerDef
function tileAtlas.getSticker(spriteId)
    assert(initialized, "TileAtlas.init() must be called before querying stickers")
    return assert(stickers[spriteId], "Unknown sticker sprite: " .. tostring(spriteId))
end

---Return a deterministic list of all registered `(type, variant)` block materials for editor palettes.
---@return {type: string, variant: integer, label: string}[]
function tileAtlas.listMaterials()
    assert(initialized, "TileAtlas.init() must be called before listing materials")
    local typeNames = Util.sortedKeys(materials)

    local list = {}
    for i = 1, #typeNames do
        local name = typeNames[i]
        local variantNums = Util.sortedKeys(materials[name])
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
    assert(initialized, "TileAtlas.init() must be called before listing stickers")
    return Util.sortedKeys(stickers)
end

---Return the registered dual-grid terrain tileset ID for `terrainType` (e.g. `"dirt"` -> `"terrain.dirt"`).
---@param terrainType string
---@return string tilesetId
function tileAtlas.getTerrainTileset(terrainType)
    assert(initialized, "TileAtlas.init() must be called before querying terrain types")
    return assert(terrainTypes[terrainType], "Unknown terrain type: " .. tostring(terrainType))
end

---Return the gameplay field profile for `terrainType`, or nil for purely visual materials (`dirt`, `sand`).
---@param terrainType string
---@return TerrainFieldProfile?
function tileAtlas.getTerrainFieldProfile(terrainType)
    assert(initialized, "TileAtlas.init() must be called before querying terrain field profiles")
    return terrainFieldProfiles[terrainType]
end

---Return a sorted list of all registered dual-grid terrain type IDs for editor palettes.
---@return string[]
function tileAtlas.listTerrainTypes()
    assert(initialized, "TileAtlas.init() must be called before listing terrain types")
    return Util.sortedKeys(terrainTypes)
end

return tileAtlas
