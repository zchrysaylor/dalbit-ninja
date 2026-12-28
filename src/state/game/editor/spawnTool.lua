---Parameterized editor tool factory for placing and erasing authored Husk and Soul spawns
---with inert visual-only preview ghosts rendered inside Pass 2 Y-sorting.

---@class SpawnEditorTarget
---@field tool "husk"|"soul"
---@field mode EditorStrokeMode
---@field x number
---@field y number
---@field apex integer
---@field id? string
---@field inBounds boolean
---@field key string

local SPAWN_SNAP = 4
local ERASE_RADIUS = 12

local spawnTool = {}

---Create an editor tool object for either `"husk"` or `"soul"` spawn authoring.
---@param kind "husk"|"soul"
---@return table tool
function spawnTool.new(kind)
    local isHusk = (kind == "husk")
    local listField = isHusk and "huskIds" or "soulIds"
    local idxField = isHusk and "huskIdx" or "soulIdx"
    local spawnKey = isHusk and "husks" or "souls"
    local labelPrefix = kind:upper() .. ": "

    local tool = {
        id = kind,
        supportsDrag = false,
    }

    ---Return the currently selected Husk or Soul ID.
    ---@param editor EditorState
    ---@return string
    function tool.label(editor)
        return editor[listField][editor[idxField]] or "none"
    end

    ---Return the HUD summary text for the selected spawn item.
    ---@param editor EditorState
    ---@return string
    function tool.hudSummary(editor)
        return labelPrefix .. tool.label(editor)
    end

    ---Cycle the selected Husk or Soul ID by `delta`.
    ---@param editor EditorState
    ---@param delta integer
    ---@return nil
    function tool.cycleItem(editor, delta)
        editor[idxField] = editor.wrapIndex(editor[idxField], delta, #editor[listField])
    end

    ---Resolve the snapped spawn placement or removal target under the cursor.
    ---@param editor EditorState
    ---@param mode EditorStrokeMode
    ---@param groundX number
    ---@param groundY number
    ---@return SpawnEditorTarget
    function tool.resolve(editor, mode, groundX, groundY)
        local mapData = editor.realm.mapData
        local sx = editor.snapValue(groundX, SPAWN_SNAP)
        local sy = editor.snapValue(groundY, SPAWN_SNAP)
        local col, row = mapData:worldToCell(sx, sy)
        local id = editor[listField][editor[idxField]]
        return {
            tool = kind,
            mode = mode,
            x = sx,
            y = sy,
            apex = editor.workApex,
            id = id,
            inBounds = mapData:inBounds(col, row),
            key = string.format("%s:%s:%s:%d:%d:%d", kind, mode, tostring(id), sx, sy, editor.workApex),
        }
    end

    ---Add or remove the resolved spawn entry on `editor.realm.mapData`.
    ---@param editor EditorState
    ---@param target SpawnEditorTarget
    ---@return boolean mutated
    function tool.commit(editor, target)
        if not target.inBounds or not target.id then
            return false
        end

        local mapData = editor.realm.mapData
        if target.mode == "remove" then
            return mapData:removeSpawnNear(spawnKey, target.x, target.y, target.apex, ERASE_RADIUS)
        end
        mapData:addSpawn(spawnKey, {
            id = target.id,
            x = target.x,
            y = target.y,
            apex = target.apex,
        })
        return true
    end

    ---Sync the cached inert preview ghost onto `Realm` so it sorts accurately with cliffs.
    ---@param editor EditorState
    ---@return nil
    function tool.syncGhost(editor)
        if editor.eraseMode then
            editor.realm:setEditorGhost(nil)
            return
        end

        local target = editor:resolveTarget("place") --[[@as SpawnEditorTarget]]
        if not target.inBounds or not target.id then
            editor.realm:setEditorGhost(nil)
            return
        end

        local record = editor:getGhostRecord(kind, target.id)
        if not record then
            editor.realm:setEditorGhost(nil)
            return
        end

        local ghost = record.vessel
        ghost.x = target.x
        ghost.y = target.y + record.bodyOffsetY
        ghost.elevation = Height.toPixels(target.apex)
        ghost.z = 0
        editor.realm:refreshVesselSupport(ghost)
        editor.realm:setEditorGhost(ghost, 0.5)
    end

    ---Draw the anchor crosshair (place) or erase radius circle (remove).
    ---The translucent ghost Vessel itself renders Y-sorted inside `TileRenderer:draw`.
    ---@param editor EditorState
    ---@param target SpawnEditorTarget
    ---@return nil
    function tool.drawPreview(editor, target)
        if not target.inBounds then
            return
        end
        local drawY = target.y - Height.toPixels(target.apex)
        if target.mode == "remove" then
            love.graphics.setColor(0.92, 0.42, 0.30, 0.85)
            love.graphics.circle("line", target.x, drawY, ERASE_RADIUS)
        else
            love.graphics.setColor(0.91, 0.76, 0.44, 0.9)
            love.graphics.line(target.x - 4, drawY, target.x + 4, drawY)
            love.graphics.line(target.x, drawY - 4, target.x, drawY + 4)
        end
    end

    return tool
end

return spawnTool
