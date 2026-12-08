---Runtime sprite composition helpers for multi-tile props assembled from tileset sheets.

---@class spriteCompose
local spriteCompose = {}

local TILE_SIZE = 16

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
function spriteCompose.populateBridgeSprites(artTable)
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

return spriteCompose
