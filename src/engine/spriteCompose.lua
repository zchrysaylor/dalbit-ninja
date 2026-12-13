---Runtime sprite composition helpers for multi-tile props assembled from tileset sheets.

---@class spriteCompose
local spriteCompose = {}

local DEFAULT_TILE_SIZE = 16

---Compose a multi-tile `love.Image` by pasting tiles from `sourceData` according to a 2D `{ col, row }` layout.
---@param sourceData love.ImageData
---@param layout integer[][][] Rows of `{ col, row }` (1-based) coordinates.
---@param tileSize? integer Tile dimension in pixels (defaults to 16).
---@return love.Image
function spriteCompose.composeTiles(sourceData, layout, tileSize)
    local size = tileSize or DEFAULT_TILE_SIZE
    local rows = #layout
    local cols = #layout[1]
    local out = love.image.newImageData(cols * size, rows * size)
    for r = 1, rows do
        for c = 1, cols do
            local coord = layout[r][c]
            out:paste(
                sourceData,
                (c - 1) * size,
                (r - 1) * size,
                (coord[1] - 1) * size,
                (coord[2] - 1) * size,
                size,
                size
            )
        end
    end
    local img = love.graphics.newImage(out)
    img:setFilter("nearest", "nearest")
    return img
end

return spriteCompose
