---Editor tool for placing and erasing free-placed surface sticker decals.

---@class StickerEditorTarget
---@field tool "sticker"
---@field mode EditorStrokeMode
---@field x number
---@field y number
---@field apex integer
---@field sprite? string
---@field inBounds boolean
---@field key string

local STICKER_SNAP = 2
local ERASE_RADIUS = 12

local stickerTool = {
    id = "sticker",
    supportsDrag = false,
}

---Return the currently selected sticker label.
---@param editor EditorState
---@return string
function stickerTool.label(editor)
    return editor.stickers[editor.stickerIdx] or "none"
end

---Format the compact HUD summary for the sticker tool.
---@param editor EditorState
---@return string
function stickerTool.hudSummary(editor)
    return "STICKER: " .. stickerTool.label(editor)
end

---Cycle the selected sticker sprite.
---@param editor EditorState
---@param delta integer
---@return nil
function stickerTool.cycleItem(editor, delta)
    editor.stickerIdx = editor.wrapIndex(editor.stickerIdx, delta, #editor.stickers)
end

---Resolve the snapped sticker placement/removal target.
---@param editor EditorState
---@param mode EditorStrokeMode
---@param groundX number
---@param groundY number
---@return StickerEditorTarget
function stickerTool.resolve(editor, mode, groundX, groundY)
    local mapData = editor.realm.mapData
    local sx = editor.snapValue(groundX, STICKER_SNAP)
    local sy = editor.snapValue(groundY, STICKER_SNAP)
    local col, row = mapData:worldToCell(sx, sy)
    local sprite = editor.stickers[editor.stickerIdx]
    return {
        tool = "sticker",
        mode = mode,
        x = sx,
        y = sy,
        apex = editor.workApex,
        sprite = sprite,
        inBounds = mapData:inBounds(col, row),
        key = string.format("%s:%s:%d:%d:%d", mode, tostring(sprite), sx, sy, editor.workApex),
    }
end

---Commit a resolved sticker placement or erasure.
---@param editor EditorState
---@param target StickerEditorTarget
---@return boolean mutated
function stickerTool.commit(editor, target)
    if not target.inBounds or not target.sprite then
        return false
    end

    local mapData = editor.realm.mapData
    local mutated
    if target.mode == "place" then
        mapData:addSticker({
            sprite = target.sprite,
            x = target.x,
            y = target.y,
            apex = target.apex,
        })
        mutated = true
    else
        mutated = mapData:removeStickerNear(target.x, target.y, target.apex, ERASE_RADIUS)
    end

    if mutated then
        editor.realm:rebuildMap()
    end
    return mutated
end

---Draw the sticker ghost or erase radius indicator.
---@param editor EditorState
---@param target StickerEditorTarget
---@return nil
function stickerTool.drawPreview(editor, target)
    if not target.inBounds or not target.sprite then
        return
    end

    local drawY = target.y - Height.toPixels(target.apex)
    if target.mode == "remove" then
        love.graphics.setColor(0.92, 0.42, 0.30, 0.85)
        love.graphics.circle("line", target.x, drawY, ERASE_RADIUS)
    else
        local def = TileAtlas.getSticker(target.sprite)
        love.graphics.setColor(1, 1, 1, 0.6)
        love.graphics.draw(
            def.image,
            def.quad,
            math.floor(target.x - def.width / 2),
            math.floor(drawY - def.height / 2)
        )
        love.graphics.setColor(0.91, 0.76, 0.44, 0.8)
        love.graphics.circle("line", target.x, drawY, 3)
    end
end

return stickerTool
