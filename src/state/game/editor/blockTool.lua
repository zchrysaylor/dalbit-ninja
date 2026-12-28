---Editor tool for placing and removing height-interval blocks.
---Shares autotile classification (`tileRules`) with the map tile builder and merges adjacent
---same-apex same-capTileset neighbor cells so previews match compiled caps, inner corners, and walls.

local grid = require("src.tilemap.grid")
local tileRules = require("src.tilemap.tileRules")

---@class BlockPlaceCell
---@field col integer
---@field row integer

---@class BlockRemoveBox
---@field col integer
---@field row integer
---@field cutoff integer
---@field bottom integer
---@field top integer

---@class BlockEditorTarget
---@field tool "block"
---@field mode EditorStrokeMode
---@field anchorCol integer
---@field anchorRow integer
---@field minC integer
---@field maxC integer
---@field minR integer
---@field maxR integer
---@field workApex integer
---@field zSpan integer
---@field material {type: string, variant: integer, label: string}
---@field key string
---@field placeCells BlockPlaceCell[]
---@field blockedCells BlockPlaceCell[]
---@field removeBoxes BlockRemoveBox[]

local MAX_ZSPAN = 8
local inLookup = grid.contains

local blockTool = {
    id = "block",
    supportsDrag = true,
}

---Return the currently selected material label.
---@param editor EditorState
---@return string
function blockTool.label(editor)
    return editor:getCurrentMaterial().label
end

---Format the compact HUD summary for the block tool.
---@param editor EditorState
---@return string
function blockTool.hudSummary(editor)
    return string.format(
        "BLOCK: %s %dx%d z=%d%s",
        blockTool.label(editor),
        editor.brushSpan,
        editor.brushSpan,
        editor.zSpan,
        editor.allowFloating and " FLOAT" or ""
    )
end

---Cycle the selected block material.
---@param editor EditorState
---@param delta integer
---@return nil
function blockTool.cycleItem(editor, delta)
    editor.materialIdx = editor.wrapIndex(editor.materialIdx, delta, #editor.materials)
end

---Adjust block thickness (`zSpan`).
---@param editor EditorState
---@param delta integer
---@return nil
function blockTool.adjustSecondary(editor, delta)
    editor.zSpan = math.max(1, math.min(MAX_ZSPAN, editor.zSpan + delta))
end

---Resolve the exact cells to place or remove for both preview and commit.
---@param editor EditorState
---@param mode EditorStrokeMode
---@param groundX number
---@param groundY number
---@return BlockEditorTarget
function blockTool.resolve(editor, mode, groundX, groundY)
    local mapData = editor.realm.mapData
    local anchorCol, anchorRow = mapData:worldToCell(groundX, groundY)
    local half = math.floor((editor.brushSpan - 1) / 2)
    local minC = anchorCol - half
    local maxC = minC + editor.brushSpan - 1
    local minR = anchorRow - half
    local maxR = minR + editor.brushSpan - 1

    ---@type BlockEditorTarget
    local target = {
        tool = "block",
        mode = mode,
        anchorCol = anchorCol,
        anchorRow = anchorRow,
        minC = minC,
        maxC = maxC,
        minR = minR,
        maxR = maxR,
        workApex = editor.workApex,
        zSpan = editor.zSpan,
        material = editor:getCurrentMaterial(),
        key = string.format("%s:%d:%d:%d:%d", mode, anchorCol, anchorRow, editor.workApex, editor.zSpan),
        placeCells = {},
        blockedCells = {},
        removeBoxes = {},
    }

    if mode == "place" then
        local bottom = editor.workApex
        local top = editor.workApex + editor.zSpan
        for r = minR, maxR do
            for c = minC, maxC do
                if mapData:canPlaceBlock(c, r, bottom, top, editor.allowFloating) then
                    target.placeCells[#target.placeCells + 1] = { col = c, row = r }
                elseif mapData:inBounds(c, r) then
                    target.blockedCells[#target.blockedCells + 1] = { col = c, row = r }
                end
            end
        end
    else
        for r = minR, maxR do
            for c = minC, maxC do
                local cell = mapData:getCell(c, r)
                if cell and #cell.layers > 0 then
                    local cutoff = nil
                    local minBottom = nil
                    local maxTop = nil
                    for i = 1, #cell.layers do
                        local layer = cell.layers[i]
                        if layer.top > editor.workApex then
                            cutoff = editor.workApex
                            if not minBottom or layer.bottom < minBottom then
                                minBottom = layer.bottom
                            end
                            if not maxTop or layer.top > maxTop then
                                maxTop = layer.top
                            end
                        end
                    end
                    -- If cursor sits flush on top of a block (top == workApex), remove that top layer.
                    -- Never delete blocks strictly below `workApex`.
                    if not cutoff then
                        local topLayer = cell.layers[#cell.layers]
                        if topLayer.top == editor.workApex then
                            cutoff = topLayer.bottom
                            minBottom = topLayer.bottom
                            maxTop = topLayer.top
                        end
                    end
                    if cutoff ~= nil then
                        target.removeBoxes[#target.removeBoxes + 1] = {
                            col = c,
                            row = r,
                            cutoff = cutoff,
                            bottom = minBottom,
                            top = maxTop,
                        }
                    end
                end
            end
        end
    end

    return target
end

---Commit a resolved block target against `MapData` and rebuild geometry.
---@param editor EditorState
---@param target BlockEditorTarget
---@return boolean mutated
function blockTool.commit(editor, target)
    local mapData = editor.realm.mapData
    local mutated = false

    if target.mode == "place" then
        if #target.placeCells == 0 then
            return false
        end
        local mat = target.material
        local layer = {
            bottom = target.workApex,
            top = target.workApex + target.zSpan,
            type = mat.type,
            variant = mat.variant,
        }
        for i = 1, #target.placeCells do
            local cell = target.placeCells[i]
            mapData:insertLayer(cell.col, cell.row, layer)
        end
        mutated = true
    else
        if #target.removeBoxes == 0 then
            return false
        end
        for i = 1, #target.removeBoxes do
            local box = target.removeBoxes[i]
            if mapData:removeLayersAtOrAbove(box.col, box.row, box.cutoff) then
                mutated = true
            end
        end
    end

    return mutated
end

---Return true if cell `(c, r)` in `mapData` already has an exposed surface at `apex` using `capTileset`.
---@param mapData MapData
---@param c integer
---@param r integer
---@param apex integer
---@param capTileset string
---@return boolean
local function hasExistingCapNeighbor(mapData, c, r, apex, capTileset)
    local cell = mapData:getCell(c, r)
    if not cell then
        return false
    end
    local layers = cell.layers
    for i = 1, #layers do
        local layer = layers[i]
        if layer.top == apex then
            local mat = TileAtlas.getMaterial(layer.type, layer.variant)
            if mat.capTileset == capTileset then
                return true
            end
        end
    end
    return false
end

---Draw translucent cap and wall ghost tiles for a block place preview using shared `tileRules`.
---@param editor EditorState
---@param target BlockEditorTarget
---@return nil
local function drawBlockPlacePreview(editor, target)
    local mapData = editor.realm.mapData
    if not mapData then
        return
    end
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local mat = TileAtlas.getMaterial(target.material.type, target.material.variant)
    local capSet = TileAtlas.getTileset(mat.capTileset)
    local wallSet = TileAtlas.getTileset(mat.wallTileset)
    local topApex = target.workApex + target.zSpan
    local elev = Height.toPixels(topApex)
    local baseElev = Height.toPixels(target.workApex)

    local brushLookup = {}
    local capLookup = {}
    for i = 1, #target.placeCells do
        local cell = target.placeCells[i]
        brushLookup[cell.row] = brushLookup[cell.row] or {}
        brushLookup[cell.row][cell.col] = true
        capLookup[cell.row] = capLookup[cell.row] or {}
        capLookup[cell.row][cell.col] = true
    end

    -- Include 1-ring existing neighbors sharing `(topApex, capTileset)` so preview shows real inner corners & joins.
    for r = target.minR - 1, target.maxR + 1 do
        for c = target.minC - 1, target.maxC + 1 do
            if not inLookup(capLookup, c, r) and hasExistingCapNeighbor(mapData, c, r, topApex, mat.capTileset) then
                capLookup[r] = capLookup[r] or {}
                capLookup[r][c] = true
            end
        end
    end

    -- Draw translucent preview walls first, then caps on top.
    love.graphics.setColor(1, 1, 1, 0.55)
    local dropPx = Height.toPixels(target.zSpan)
    local wallTuck = capSet.wallTuck or 0

    for i = 1, #target.placeCells do
        local c, r = target.placeCells[i].col, target.placeCells[i].row
        if not inLookup(brushLookup, c, r + 1) then
            local hasLeft = inLookup(brushLookup, c - 1, r) and not inLookup(brushLookup, c - 1, r + 1)
            local hasRight = inLookup(brushLookup, c + 1, r) and not inLookup(brushLookup, c + 1, r + 1)
            local wallRows, clipTop = tileRules.computeWallMetrics(dropPx, tileH, wallTuck)
            local wallTopY = r * tileH - baseElev - wallRows * tileH
            for rowIdx = 0, wallRows - 1 do
                local isBottom = (rowIdx == wallRows - 1)
                local clip = rowIdx == 0 and clipTop or 0
                local wallTile = tileRules.classifyWallTile(isBottom, hasLeft, hasRight, clip)
                local quad = TileAtlas.getQuad(mat.wallTileset, wallTile)
                love.graphics.draw(wallSet.image, quad, (c - 1) * tileW, wallTopY + rowIdx * tileH + clip)
            end
        end
    end

    for i = 1, #target.placeCells do
        local c, r = target.placeCells[i].col, target.placeCells[i].row
        local tileId, cuts = tileRules.classifyCapTile(capLookup, capSet, c, r)
        local quad = TileAtlas.getQuad(mat.capTileset, tileId)
        local x, y = (c - 1) * tileW, (r - 1) * tileH - elev
        for _, cut in ipairs(tileRules.stepBacking(mapData, capLookup, capSet, c, r, topApex)) do
            local inset, image = TileAtlas.getQuad(cut.tileset, "wallInset")
            love.graphics.draw(image, inset, x + tileW * cut.x, y + tileH * cut.y)
        end
        love.graphics.draw(capSet.image, quad, x, y)
        for _, cut in ipairs(cuts) do
            love.graphics.draw(capSet.image, capSet.quads[cut.id], x + tileW * cut.x, y + tileH * cut.y)
        end
    end

    -- Outline eligible cells in gold and ineligible cells in red.
    love.graphics.setColor(0.91, 0.76, 0.44, 0.85)
    for i = 1, #target.placeCells do
        local c, r = target.placeCells[i].col, target.placeCells[i].row
        love.graphics.rectangle("line", (c - 1) * tileW, (r - 1) * tileH - elev, tileW, tileH)
    end

    love.graphics.setColor(0.81, 0.34, 0.24, 0.45)
    for i = 1, #target.blockedCells do
        local c, r = target.blockedCells[i].col, target.blockedCells[i].row
        love.graphics.rectangle("fill", (c - 1) * tileW, (r - 1) * tileH - baseElev, tileW, tileH)
    end
end

---Draw a 3D wireframe volume preview over every block interval that a remove action would delete.
---@param editor EditorState
---@param target BlockEditorTarget
---@return nil
local function drawBlockRemovePreview(editor, target)
    local mapData = editor.realm.mapData
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight

    for i = 1, #target.removeBoxes do
        local box = target.removeBoxes[i]
        local x = (box.col - 1) * tileW
        local y = (box.row - 1) * tileH
        local topY = y - Height.toPixels(box.top)
        local botY = y - Height.toPixels(box.bottom)

        love.graphics.setColor(0.81, 0.34, 0.24, 0.28)
        love.graphics.rectangle("fill", x, topY, tileW, tileH)
        love.graphics.rectangle("fill", x, topY + tileH, tileW, botY - topY)

        love.graphics.setColor(0.92, 0.42, 0.30, 0.95)
        love.graphics.rectangle("line", x, topY, tileW, tileH)
        love.graphics.rectangle("line", x, botY, tileW, tileH)
        love.graphics.line(x, topY + tileH, x, botY + tileH)
        love.graphics.line(x + tileW, topY + tileH, x + tileW, botY + tileH)
    end
end

---Draw the world-space block place or remove preview.
---@param editor EditorState
---@param target BlockEditorTarget
---@return nil
function blockTool.drawPreview(editor, target)
    if target.mode == "remove" then
        drawBlockRemovePreview(editor, target)
    else
        drawBlockPlacePreview(editor, target)
    end
end

return blockTool
