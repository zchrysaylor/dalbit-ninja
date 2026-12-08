---Editor tool for painting and erasing height-aware dual-grid terrain vertices.

local tileRules = require("src.realm.tileRules")

---@class TerrainEditorTarget
---@field tool "terrain"
---@field mode EditorStrokeMode
---@field anchorVx integer
---@field anchorVy integer
---@field minVx integer
---@field maxVx integer
---@field minVy integer
---@field maxVy integer
---@field workApex integer
---@field terrainType? string
---@field layer string
---@field vertices {vx: integer, vy: integer}[]
---@field blockedVertices {vx: integer, vy: integer}[]
---@field key string

local terrainTool = {
    id = "terrain",
    supportsDrag = true,
}

---Return the currently selected terrain material label.
---@param editor EditorState
---@return string
function terrainTool.label(editor)
    return editor.terrainTypes[editor.terrainIdx] or "none"
end

---Format the compact HUD summary for the terrain tool.
---@param editor EditorState
---@return string
function terrainTool.hudSummary(editor)
    return string.format(
        "TERRAIN: %s (%s) %dx%d",
        terrainTool.label(editor),
        MapData.TERRAIN_LAYERS[editor.terrainLayerIdx] or "floor",
        editor.brushSpan,
        editor.brushSpan
    )
end

---Cycle the selected terrain paint material.
---@param editor EditorState
---@param delta integer
---@return nil
function terrainTool.cycleItem(editor, delta)
    editor.terrainIdx = editor.wrapIndex(editor.terrainIdx, delta, #editor.terrainTypes)
end

---Cycle the active dual-grid terrain paint layer (`floor`/`grit`/`turf`/`accent`).
---@param editor EditorState
---@param delta integer
---@return nil
function terrainTool.adjustSecondary(editor, delta)
    editor.terrainLayerIdx = editor.wrapIndex(editor.terrainLayerIdx, delta, #MapData.TERRAIN_LAYERS)
end

---Resolve the exact terrain vertices to paint or erase for both preview and commit.
---@param editor EditorState
---@param mode EditorStrokeMode
---@param groundX number
---@param groundY number
---@return TerrainEditorTarget
function terrainTool.resolve(editor, mode, groundX, groundY)
    local mapData = editor.realm.mapData
    local mapQuery = editor.realm.mapQuery
    local anchorVx = math.floor(groundX / mapData.tileWidth + 0.5) + 1
    local anchorVy = math.floor(groundY / mapData.tileHeight + 0.5) + 1
    local half = math.floor((editor.brushSpan - 1) / 2)
    local minVx = anchorVx - half
    local maxVx = minVx + editor.brushSpan - 1
    local minVy = anchorVy - half
    local maxVy = minVy + editor.brushSpan - 1
    local terrainType = editor.terrainTypes[editor.terrainIdx]
    local layer = MapData.TERRAIN_LAYERS[editor.terrainLayerIdx] or "floor"

    local vertices = {}
    local blockedVertices = {}
    for vy = minVy, maxVy do
        for vx = minVx, maxVx do
            if mapData:inVertexBounds(vx, vy) then
                if mode == "place" then
                    if mapQuery and mapQuery:canVertexReceiveTerrain(vx, vy, editor.workApex) then
                        vertices[#vertices + 1] = { vx = vx, vy = vy }
                    else
                        blockedVertices[#blockedVertices + 1] = { vx = vx, vy = vy }
                    end
                elseif mapData:getTerrainVertex(vx, vy, editor.workApex, layer) ~= nil then
                    vertices[#vertices + 1] = { vx = vx, vy = vy }
                end
            end
        end
    end

    return {
        tool = "terrain",
        mode = mode,
        anchorVx = anchorVx,
        anchorVy = anchorVy,
        minVx = minVx,
        maxVx = maxVx,
        minVy = minVy,
        maxVy = maxVy,
        workApex = editor.workApex,
        terrainType = terrainType,
        layer = layer,
        vertices = vertices,
        blockedVertices = blockedVertices,
        key = string.format(
            "terrain:%s:%s:%s:%d:%d:%d:%d",
            mode,
            tostring(terrainType),
            layer,
            anchorVx,
            anchorVy,
            editor.workApex,
            editor.brushSpan
        ),
    }
end

---Commit a resolved terrain target against `MapData` and rebuild tiles.
---@param editor EditorState
---@param target TerrainEditorTarget
---@return boolean mutated
function terrainTool.commit(editor, target)
    if #target.vertices == 0 or (target.mode == "place" and not target.terrainType) then
        return false
    end

    local mapData = editor.realm.mapData
    local value = target.mode == "place" and target.terrainType or nil
    local mutated = false
    for i = 1, #target.vertices do
        local v = target.vertices[i]
        if mapData:setTerrainVertex(v.vx, v.vy, target.workApex, target.layer, value) then
            mutated = true
        end
    end
    if mutated then
        editor.realm:rebuildMap()
    end
    return mutated
end

---Draw real dual-grid ghost tiles for terrain placement, or a red vertex outline for terrain erasure.
---@param editor EditorState
---@param target TerrainEditorTarget
---@return nil
function terrainTool.drawPreview(editor, target)
    local mapData = editor.realm.mapData
    local mapQuery = editor.realm.mapQuery
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local elev = Height.toPixels(target.workApex)

    if target.mode == "place" and target.terrainType then
        if #target.vertices > 0 then
            local tilesetId = TileAtlas.getTerrainTileset(target.terrainType)
            local set = TileAtlas.getTileset(tilesetId)
            local brushVerts = {}
            local affectedCells = {}

            for i = 1, #target.vertices do
                local vx, vy = target.vertices[i].vx, target.vertices[i].vy
                brushVerts[vy] = brushVerts[vy] or {}
                brushVerts[vy][vx] = true
                for dr = -1, 0 do
                    for dc = -1, 0 do
                        local c, r = vx + dc, vy + dr
                        if mapData:inBounds(c, r) then
                            affectedCells[r] = affectedCells[r] or {}
                            affectedCells[r][c] = true
                        end
                    end
                end
            end

            local function hasVertex(vx, vy)
                if brushVerts[vy] and brushVerts[vy][vx] then
                    return true
                end
                return mapData:getTerrainVertex(vx, vy, target.workApex, target.layer) == target.terrainType
            end

            love.graphics.setColor(1, 1, 1, 0.6)
            for r, cols in pairs(affectedCells) do
                for c in pairs(cols) do
                    if mapQuery and mapQuery:canCellReceiveTerrain(c, r, target.workApex) then
                        local mask = 0
                        if hasVertex(c + 1, r + 1) then
                            mask = mask + 1 -- SE
                        end
                        if hasVertex(c, r + 1) then
                            mask = mask + 2 -- SW
                        end
                        if hasVertex(c, r) then
                            mask = mask + 4 -- NW
                        end
                        if hasVertex(c + 1, r) then
                            mask = mask + 8 -- NE
                        end
                        local tileIds = tileRules.classifyTerrainMask(mask, tilesetId)
                        for ki = 1, #tileIds do
                            local quad = TileAtlas.getQuad(tilesetId, tileIds[ki])
                            love.graphics.draw(set.image, quad, (c - 1) * tileW, (r - 1) * tileH - elev)
                        end
                    end
                end
            end

            love.graphics.setColor(0.91, 0.76, 0.44, 0.9)
            for i = 1, #target.vertices do
                local vx, vy = target.vertices[i].vx, target.vertices[i].vy
                local px = (vx - 1) * tileW
                local py = (vy - 1) * tileH - elev
                love.graphics.rectangle("fill", px - 2, py - 2, 4, 4)
            end
        end

        if target.blockedVertices and #target.blockedVertices > 0 then
            love.graphics.setColor(0.92, 0.42, 0.30, 0.85)
            for i = 1, #target.blockedVertices do
                local vx, vy = target.blockedVertices[i].vx, target.blockedVertices[i].vy
                local px = (vx - 1) * tileW
                local py = (vy - 1) * tileH - elev
                love.graphics.rectangle("line", px - 3, py - 3, 6, 6)
            end
        end
    elseif #target.vertices > 0 then
        local x0 = (target.minVx - 1) * tileW - tileW / 2
        local y0 = (target.minVy - 1) * tileH - elev - tileH / 2
        local w = (target.maxVx - target.minVx + 1) * tileW
        local h = (target.maxVy - target.minVy + 1) * tileH
        love.graphics.setColor(0.81, 0.34, 0.24, 0.25)
        love.graphics.rectangle("fill", x0, y0, w, h)
        love.graphics.setColor(0.92, 0.42, 0.30, 0.95)
        love.graphics.rectangle("line", x0, y0, w, h)
        for i = 1, #target.vertices do
            local vx, vy = target.vertices[i].vx, target.vertices[i].vy
            local px = (vx - 1) * tileW
            local py = (vy - 1) * tileH - elev
            love.graphics.rectangle("fill", px - 2, py - 2, 4, 4)
        end
    end
end

return terrainTool
