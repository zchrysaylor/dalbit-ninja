local BaseState = require("src.state.BaseState")

---@alias EditorTool "block"|"sticker"|"husk"|"soul"|"terrain"
---@alias EditorStrokeMode "place"|"remove"

---@class EditorStroke
---@field mode EditorStrokeMode
---@field preSnapshot string Serialized `MapData` captured before the stroke began.
---@field mutated boolean True once at least one mutation succeeded during this stroke.
---@field lastTargetKey? string Last applied anchor key so stationary drags do not re-apply.

---@class EditorGhostRecord
---@field vessel Vessel Inactive real Husk/Soul instance rendered through `TileRenderer`.
---@field bodyOffsetY number `vessel.y - anchorY` offset captured at spawn time.

---In-game live tilemap editor pushed onto `GStateStack` over `PlayState`.
---Pauses gameplay while `Realm` continues rendering underneath. Supports a working height plane
---(`workApex`), visible-surface picking, block/sticker/spawn tools with real previews & sorted ghosts,
---coalesced drag-stroke undo/redo, deterministic dirty tracking, and direct dev-mode save to `maps/`.
---@class EditorState : BaseState
---@field inputContext InputContext
---@field realm Realm Active realm being edited.
---@field workApex integer Current editing plane height in `TILE_Z` steps.
---@field tool EditorTool Active tool (`"block"`, `"sticker"`, `"husk"`, `"soul"`, `"terrain"`).
---@field materials {type: string, variant: integer, label: string}[]
---@field stickers string[]
---@field huskIds string[]
---@field soulIds string[]
---@field terrainTypes string[]
---@field materialIdx integer
---@field stickerIdx integer
---@field huskIdx integer
---@field soulIdx integer
---@field terrainIdx integer
---@field terrainLayerIdx integer Active index into `MapData.TERRAIN_LAYERS`.
---@field brushSpan integer Block footprint width & height in cells (`1..5`).
---@field zSpan integer Block thickness in `TILE_Z` steps (`1..8`).
---@field allowFloating boolean Whether blocks can be placed without support underneath.
---@field eraseMode boolean When true, hover previews removal and left-click removes instead of placing.
---@field showGrid boolean Whether to draw the working-plane tile grid.
---@field camX number Free-pan camera X in world pixels.
---@field camY number Free-pan camera Y in world pixels.
---@field undoStack string[] Serialized `MapData` snapshots for undo.
---@field redoStack string[] Serialized `MapData` snapshots for redo.
---@field activeStroke EditorStroke? Currently held click-or-drag stroke.
---@field ghostCache table<string, EditorGhostRecord> Cached inactive Vessels for real sorted spawn ghosts.
---@field statusMessage string Brief status feedback shown in the compact HUD.
---@field statusTimer number Seconds remaining to show `statusMessage`.
local EditorState = {}
EditorState.__index = EditorState
setmetatable(EditorState, { __index = BaseState })

---@type string
EditorState.STATE_NAME = "editor"

local PAN_SPEED = 160
local MAX_BRUSH_SPAN = 5
local MAX_ZSPAN = 8
local MAX_WORK_APEX = 12
local MAX_UNDO_DEPTH = 64
local STICKER_SNAP = 2
local SPAWN_SNAP = 4
local ERASE_RADIUS = 12
local STATUS_DURATION = 2.0

local CAP_PREVIEW_MASK = {
    [0] = "capSolo",
    [1] = "capVS",
    [2] = "capHW",
    [3] = "capSW",
    [4] = "capVN",
    [5] = "capVX",
    [6] = "capNW",
    [7] = "capW",
    [8] = "capHE",
    [9] = "capSE",
    [10] = "capHX",
    [11] = "capS",
    [12] = "capNE",
    [13] = "capE",
    [14] = "capN",
    [15] = "capX",
}

---Return sorted keys of a registry table.
---@param tbl table<string, any>
---@return string[]
local function sortedKeys(tbl)
    local keys = {}
    for k in pairs(tbl) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    return keys
end

---Snap a coordinate to the nearest multiple of `step`.
---@param value number
---@param step number
---@return number
local function snapValue(value, step)
    return math.floor(value / step + 0.5) * step
end

---Cycle a 1-based index within `1..count`.
---@param idx integer
---@param delta integer
---@param count integer
---@return integer
local function wrapIndex(idx, delta, count)
    if count <= 0 then
        return 1
    end
    return ((idx - 1 + delta) % count) + 1
end

---Set a brief HUD status toast.
---@param msg string
---@return nil
function EditorState:setStatus(msg)
    self.statusMessage = msg
    self.statusTimer = STATUS_DURATION
end

---Return the currently selected block material descriptor.
---@return {type: string, variant: integer, label: string}
function EditorState:getCurrentMaterial()
    return self.materials[self.materialIdx]
end

---Return the currently selected item label for the active tool.
---@return string
function EditorState:getCurrentItemLabel()
    if self.tool == "block" then
        return self:getCurrentMaterial().label
    elseif self.tool == "sticker" then
        return self.stickers[self.stickerIdx] or "none"
    elseif self.tool == "husk" then
        return self.huskIds[self.huskIdx] or "none"
    elseif self.tool == "terrain" then
        return self.terrainTypes[self.terrainIdx] or "none"
    end
    return self.soulIds[self.soulIdx] or "none"
end

---Return (or lazily create) a cached inactive real Husk/Soul instance for sorted ghost previews.
---@param kind "husk"|"soul"
---@param id string
---@return EditorGhostRecord?
function EditorState:getGhostRecord(kind, id)
    local key = kind .. ":" .. id
    local cached = self.ghostCache[key]
    if cached then
        return cached
    end

    local obj = { id = id, x = 0, y = 0, apex = 0 }
    local vessel
    if kind == "husk" then
        vessel = HuskSpawner.spawn(self.realm.physics, obj)
    else
        vessel = SoulSpawner.spawn(self.realm.physics, self.realm.player, obj)
    end
    if not vessel then
        return nil
    end

    local bodyOffsetY = vessel.y
    -- Deactivate physics & strip combat sensors so the preview ghost never interacts with the world.
    vessel.collider:removeAllTags()
    vessel.collider.body:setActive(false)
    if vessel.hurtbox then
        if not vessel.hurtbox.fixture:isDestroyed() then
            vessel.hurtbox.fixture:destroy()
        end
        vessel.hurtbox = nil
    end
    if vessel.hitbox then
        vessel.hitbox:destroy()
        vessel.hitbox = nil
    end

    local record = { vessel = vessel, bodyOffsetY = bodyOffsetY }
    self.ghostCache[key] = record
    return record
end

---Destroy all cached preview ghost Vessels and clear the renderer's active ghost pointer.
---@return nil
function EditorState:destroyGhosts()
    if self.realm and self.realm.tileRenderer then
        self.realm.tileRenderer:setEditorGhost(nil)
    end
    for key, record in pairs(self.ghostCache) do
        record.vessel:destroy()
        self.ghostCache[key] = nil
    end
end

---Compute the shared target descriptor for both preview and commit from the current cursor position.
---Guarantees preview and commit operate on the exact same cells/coordinates.
---@param mode EditorStrokeMode
---@return table target
function EditorState:resolveTarget(mode)
    local mapData = self.realm.mapData
    local worldX, worldY = Lens.getMouseWorldPosition()
    local groundX = worldX
    local groundY = worldY + self.workApex * TILE_Z

    if self.tool == "block" then
        local anchorCol, anchorRow = mapData:worldToCell(groundX, groundY)
        local half = math.floor((self.brushSpan - 1) / 2)
        local minC = anchorCol - half
        local maxC = minC + self.brushSpan - 1
        local minR = anchorRow - half
        local maxR = minR + self.brushSpan - 1

        local target = {
            tool = "block",
            mode = mode,
            anchorCol = anchorCol,
            anchorRow = anchorRow,
            minC = minC,
            maxC = maxC,
            minR = minR,
            maxR = maxR,
            workApex = self.workApex,
            zSpan = self.zSpan,
            material = self:getCurrentMaterial(),
            key = string.format("%s:%d:%d:%d:%d", mode, anchorCol, anchorRow, self.workApex, self.zSpan),
            placeCells = {},
            blockedCells = {},
            removeBoxes = {},
        }

        if mode == "place" then
            local bottom = self.workApex
            local top = self.workApex + self.zSpan
            for r = minR, maxR do
                for c = minC, maxC do
                    if mapData:canPlaceBlock(c, r, bottom, top, self.allowFloating) then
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
                            if layer.top > self.workApex then
                                cutoff = self.workApex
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
                            if topLayer.top == self.workApex then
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

    if self.tool == "terrain" then
        local anchorVx = math.floor(groundX / mapData.tileWidth + 0.5) + 1
        local anchorVy = math.floor(groundY / mapData.tileHeight + 0.5) + 1
        local half = math.floor((self.brushSpan - 1) / 2)
        local minVx = anchorVx - half
        local maxVx = minVx + self.brushSpan - 1
        local minVy = anchorVy - half
        local maxVy = minVy + self.brushSpan - 1
        local terrainType = self.terrainTypes[self.terrainIdx]
        local layer = MapData.TERRAIN_LAYERS[self.terrainLayerIdx] or "floor"

        local compiled = self.realm.compiledMap
        local vertices = {}
        local blockedVertices = {}
        for vy = minVy, maxVy do
            for vx = minVx, maxVx do
                if mapData:inVertexBounds(vx, vy) then
                    if mode == "place" then
                        if MapCompiler.canVertexReceiveTerrain(mapData, compiled, vx, vy, self.workApex) then
                            vertices[#vertices + 1] = { vx = vx, vy = vy }
                        else
                            blockedVertices[#blockedVertices + 1] = { vx = vx, vy = vy }
                        end
                    elseif mapData:getTerrainVertex(vx, vy, self.workApex, layer) ~= nil then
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
            workApex = self.workApex,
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
                self.workApex,
                self.brushSpan
            ),
        }
    end

    if self.tool == "sticker" then
        local sx = snapValue(groundX, STICKER_SNAP)
        local sy = snapValue(groundY, STICKER_SNAP)
        local col, row = mapData:worldToCell(sx, sy)
        local sprite = self.stickers[self.stickerIdx]
        return {
            tool = "sticker",
            mode = mode,
            x = sx,
            y = sy,
            apex = self.workApex,
            sprite = sprite,
            inBounds = mapData:inBounds(col, row),
            key = string.format("%s:%s:%d:%d:%d", mode, tostring(sprite), sx, sy, self.workApex),
        }
    end

    local sx = snapValue(groundX, SPAWN_SNAP)
    local sy = snapValue(groundY, SPAWN_SNAP)
    local col, row = mapData:worldToCell(sx, sy)
    local id = self.tool == "husk" and self.huskIds[self.huskIdx] or self.soulIds[self.soulIdx]
    return {
        tool = self.tool,
        mode = mode,
        x = sx,
        y = sy,
        apex = self.workApex,
        id = id,
        inBounds = mapData:inBounds(col, row),
        key = string.format("%s:%s:%s:%d:%d:%d", self.tool, mode, tostring(id), sx, sy, self.workApex),
    }
end

---Commit a resolved target against `self.realm.mapData` and rebuild geometry/spawns as needed.
---@param target table
---@return boolean mutated
function EditorState:commitTarget(target)
    local mapData = self.realm.mapData
    local mutated = false

    if target.tool == "block" then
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

        if mutated then
            self.realm:rebuildMap()
        end
        return mutated
    end

    if target.tool == "terrain" then
        if #target.vertices == 0 or (target.mode == "place" and not target.terrainType) then
            return false
        end
        local value = target.mode == "place" and target.terrainType or nil
        for i = 1, #target.vertices do
            local v = target.vertices[i]
            if mapData:setTerrainVertex(v.vx, v.vy, target.workApex, target.layer, value) then
                mutated = true
            end
        end
        if mutated then
            self.realm:rebuildMap()
        end
        return mutated
    end

    if target.tool == "sticker" then
        if not target.inBounds or not target.sprite then
            return false
        end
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
            self.realm:rebuildMap()
        end
        return mutated
    end

    if not target.inBounds or not target.id then
        return false
    end

    local spawnKind = target.tool == "husk" and "husks" or "souls"
    if target.mode == "place" then
        mapData:addSpawn(spawnKind, {
            id = target.id,
            x = target.x,
            y = target.y,
            apex = target.apex,
        })
        mutated = true
    else
        mutated = mapData:removeSpawnNear(spawnKind, target.x, target.y, target.apex, ERASE_RADIUS)
    end

    if mutated then
        self.realm:syncSpawnsFromMapData()
    end
    return mutated
end

---Push a pre-edit serialized snapshot onto the undo stack, capping stack depth.
---@param snapshot string
---@return nil
function EditorState:pushUndoSnapshot(snapshot)
    self.undoStack[#self.undoStack + 1] = snapshot
    if #self.undoStack > MAX_UNDO_DEPTH then
        table.remove(self.undoStack, 1)
    end
    self.redoStack = {}
end

---Restore a serialized `MapData` snapshot into the live `Realm`.
---@param snapshot string
---@return nil
function EditorState:restoreSnapshot(snapshot)
    local loader = assert(loadstring(snapshot), "Failed to parse undo snapshot")
    local raw = loader()
    local restored = MapData.new(raw, self.realm.mapData.name)
    self.realm:replaceMapData(restored)
end

---Undo the most recent editor stroke.
---@return boolean undone
function EditorState:undo()
    self:endStroke()
    if #self.undoStack == 0 then
        self:setStatus("Nothing to undo")
        return false
    end

    local current = self.realm.mapData:serialize()
    local prev = table.remove(self.undoStack)
    self.redoStack[#self.redoStack + 1] = current
    self:restoreSnapshot(prev)
    self:setStatus("Undo")
    return true
end

---Redo the most recently undone editor stroke.
---@return boolean redone
function EditorState:redo()
    self:endStroke()
    if #self.redoStack == 0 then
        self:setStatus("Nothing to redo")
        return false
    end

    local current = self.realm.mapData:serialize()
    local nextSnap = table.remove(self.redoStack)
    self.undoStack[#self.undoStack + 1] = current
    self:restoreSnapshot(nextSnap)
    self:setStatus("Redo")
    return true
end

---Begin a coalesced click-or-drag edit stroke.
---@param mode EditorStrokeMode
---@return nil
function EditorState:beginStroke(mode)
    self:endStroke()
    self.activeStroke = {
        mode = mode,
        preSnapshot = self.realm.mapData:serialize(),
        mutated = false,
        lastTargetKey = nil,
    }
    self:applyActiveStroke()
end

---Apply the current cursor target within the active stroke (deduplicated by `target.key`).
---@return nil
function EditorState:applyActiveStroke()
    local stroke = self.activeStroke
    if not stroke then
        return
    end

    local target = self:resolveTarget(stroke.mode)
    if target.key == stroke.lastTargetKey then
        return
    end
    stroke.lastTargetKey = target.key

    if self:commitTarget(target) then
        stroke.mutated = true
    end
end

---Finish any active stroke, committing one coalesced undo entry if the stroke changed `MapData`.
---@return nil
function EditorState:endStroke()
    local stroke = self.activeStroke
    if not stroke then
        return
    end
    self.activeStroke = nil

    if stroke.mutated then
        self:pushUndoSnapshot(stroke.preSnapshot)
    end
end

---Pick the visible surface (top cap or exposed cliff wall face) under the cursor and set `self.workApex` to its height.
---@return boolean picked
function EditorState:pickSurfaceUnderCursor()
    local worldX, worldY = Lens.getMouseWorldPosition()
    local wallFaces = self.realm.compiledMap and self.realm.compiledMap.wallFaces or nil
    local picked = self.realm.mapData:pickSurfaceAt(worldX, worldY, wallFaces)
    if not picked then
        self:setStatus("No surface under cursor")
        return false
    end

    self.workApex = picked.apex
    local kindTag = picked.wallFace and " (wall)" or ""
    self:setStatus(string.format("Picked apex %d (%dpx)%s", picked.apex, picked.apex * TILE_Z, kindTag))
    return true
end

---Save the edited map to `maps/<name>.lua`.
---@return boolean ok
function EditorState:saveMap()
    self:endStroke()
    local ok, pathOrErr = self.realm:saveMap()
    if ok then
        self:setStatus("Saved " .. pathOrErr)
    else
        self:setStatus("Save failed: " .. pathOrErr)
    end
    return ok
end

---Update the live `TileRenderer` editor ghost for Husk/Soul tools so it sorts accurately with cliffs.
---@return nil
function EditorState:syncEditorGhost()
    local renderer = self.realm.tileRenderer
    if self.eraseMode or (self.tool ~= "husk" and self.tool ~= "soul") then
        renderer:setEditorGhost(nil)
        return
    end

    local target = self:resolveTarget("place")
    if not target.inBounds or not target.id then
        renderer:setEditorGhost(nil)
        return
    end

    local record = self:getGhostRecord(self.tool, target.id)
    if not record then
        renderer:setEditorGhost(nil)
        return
    end

    local ghost = record.vessel
    ghost.x = target.x
    ghost.y = target.y + record.bodyOffsetY
    ghost.elevation = target.apex * TILE_Z
    ghost.z = 0
    self.realm:refreshVesselSupport(ghost)
    renderer:setEditorGhost(ghost, 0.5)
end

---Called when this state becomes active.
---@param opts? table
---@return nil
function EditorState:enterState(opts)
    self.camX, self.camY = Lens.getPosition()
    self.workApex = math.floor((self.realm.player.elevation or 0) / TILE_Z)
    self:syncEditorGhost()
end

---Called when this state is popped: finalize any stroke, destroy ghosts, and snap camera back to player.
---@return nil
function EditorState:exitState()
    self:endStroke()
    self:destroyGhosts()
    Lens.snapTo(self.realm.player, self.realm.map)
end

---Handle editor keyboard and mouse actions.
---@param action InputAction
---@param phase InputPhase
---@return nil
function EditorState:handleInput(action, phase)
    if action == Input.ACTION.EDITOR_PRIMARY then
        if phase == Input.PHASE.PRESSED then
            self:beginStroke(self.eraseMode and "remove" or "place")
        else
            self:endStroke()
        end
        return
    end

    if action == Input.ACTION.EDITOR_SECONDARY then
        if phase == Input.PHASE.PRESSED then
            self:beginStroke("remove")
        else
            self:endStroke()
        end
        return
    end

    if phase == Input.PHASE.RELEASED then
        return
    end

    if action == Input.ACTION.EDITOR_CLOSE then
        GStateStack:pop()
        return
    elseif action == Input.ACTION.EDITOR_TOGGLE_ERASE then
        self.eraseMode = not self.eraseMode
        self:setStatus(self.eraseMode and "Erase mode ON" or "Erase mode OFF")
    elseif action == Input.ACTION.EDITOR_PICK then
        self:pickSurfaceUnderCursor()
    elseif action == Input.ACTION.EDITOR_APEX_DOWN then
        self.workApex = math.max(0, self.workApex - 1)
    elseif action == Input.ACTION.EDITOR_APEX_UP then
        self.workApex = math.min(MAX_WORK_APEX, self.workApex + 1)
    elseif action == Input.ACTION.EDITOR_TOOL_BLOCK then
        self.tool = "block"
    elseif action == Input.ACTION.EDITOR_TOOL_STICKER then
        self.tool = "sticker"
    elseif action == Input.ACTION.EDITOR_TOOL_HUSK then
        self.tool = "husk"
    elseif action == Input.ACTION.EDITOR_TOOL_SOUL then
        self.tool = "soul"
    elseif action == Input.ACTION.EDITOR_TOOL_TERRAIN then
        self.tool = "terrain"
    elseif action == Input.ACTION.EDITOR_ITEM_PREV or action == Input.ACTION.EDITOR_ITEM_NEXT then
        local delta = action == Input.ACTION.EDITOR_ITEM_NEXT and 1 or -1
        if self.tool == "block" then
            self.materialIdx = wrapIndex(self.materialIdx, delta, #self.materials)
        elseif self.tool == "sticker" then
            self.stickerIdx = wrapIndex(self.stickerIdx, delta, #self.stickers)
        elseif self.tool == "husk" then
            self.huskIdx = wrapIndex(self.huskIdx, delta, #self.huskIds)
        elseif self.tool == "terrain" then
            self.terrainIdx = wrapIndex(self.terrainIdx, delta, #self.terrainTypes)
        else
            self.soulIdx = wrapIndex(self.soulIdx, delta, #self.soulIds)
        end
    elseif action == Input.ACTION.EDITOR_ZSPAN_DOWN then
        if self.tool == "terrain" then
            self.terrainLayerIdx = wrapIndex(self.terrainLayerIdx, -1, #MapData.TERRAIN_LAYERS)
        else
            self.zSpan = math.max(1, self.zSpan - 1)
        end
    elseif action == Input.ACTION.EDITOR_ZSPAN_UP then
        if self.tool == "terrain" then
            self.terrainLayerIdx = wrapIndex(self.terrainLayerIdx, 1, #MapData.TERRAIN_LAYERS)
        else
            self.zSpan = math.min(MAX_ZSPAN, self.zSpan + 1)
        end
    elseif action == Input.ACTION.EDITOR_BRUSH_DOWN then
        self.brushSpan = math.max(1, self.brushSpan - 1)
    elseif action == Input.ACTION.EDITOR_BRUSH_UP then
        self.brushSpan = math.min(MAX_BRUSH_SPAN, self.brushSpan + 1)
    elseif action == Input.ACTION.EDITOR_TOGGLE_FLOAT then
        self.allowFloating = not self.allowFloating
        self:setStatus(self.allowFloating and "Floating placement ON" or "Floating placement OFF")
    elseif action == Input.ACTION.EDITOR_TOGGLE_GRID then
        self.showGrid = not self.showGrid
    elseif action == Input.ACTION.EDITOR_UNDO then
        self:undo()
    elseif action == Input.ACTION.EDITOR_REDO then
        self:redo()
    elseif action == Input.ACTION.EDITOR_SAVE then
        self:saveMap()
    end

    self:syncEditorGhost()
end

---Advance free camera panning, active block drag strokes, ghost preview placement, and status toast.
---@param dt number
---@return nil
function EditorState:update(dt)
    local dirX, dirY, isMoving = Input.getDirection()
    if isMoving then
        self.camX, self.camY = Lens.panTo(
            self.camX + dirX * PAN_SPEED * dt,
            self.camY + dirY * PAN_SPEED * dt,
            self.realm.map
        )
    end

    if self.activeStroke then
        local primaryActive = Input.isActionDown(Input.ACTION.EDITOR_PRIMARY, Input.CONTEXT.EDITOR)
        local secondaryActive = Input.isActionDown(Input.ACTION.EDITOR_SECONDARY, Input.CONTEXT.EDITOR)
        if not primaryActive and not secondaryActive then
            self:endStroke()
        elseif self.tool == "block" or self.tool == "terrain" then
            self:applyActiveStroke()
        end
    end

    if self.statusTimer > 0 then
        self.statusTimer = math.max(0, self.statusTimer - dt)
        if self.statusTimer == 0 then
            self.statusMessage = ""
        end
    end

    self:syncEditorGhost()
end

---Draw the working-plane grid shifted upward by `workApex * TILE_Z`.
---@return nil
function EditorState:drawWorkingGrid()
    local mapData = self.realm.mapData
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local mapW, mapH = mapData:getPixelDimensions()
    local shiftY = -self.workApex * TILE_Z

    love.graphics.setLineWidth(1)
    love.graphics.setColor(0.92, 0.93, 0.91, 0.16)
    for c = 0, mapData.width do
        local x = c * tileW
        love.graphics.line(x, shiftY, x, mapH + shiftY)
    end
    for r = 0, mapData.height do
        local y = r * tileH + shiftY
        love.graphics.line(0, y, mapW, y)
    end

    -- Highlight the room boundary at the active working height.
    love.graphics.setColor(0.91, 0.76, 0.44, 0.55)
    love.graphics.rectangle("line", 0, shiftY, mapW, mapH)
end

---Draw translucent cap and wall ghost tiles for a block place preview, plus blocked-cell tints.
---@param target table
---@return nil
function EditorState:drawBlockPlacePreview(target)
    local mapData = self.realm.mapData
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local mat = TileAtlas.getMaterial(target.material.type, target.material.variant)
    local capSet = TileAtlas.getTileset(mat.capTileset)
    local wallSet = TileAtlas.getTileset(mat.wallTileset)
    local topApex = target.workApex + target.zSpan
    local elev = topApex * TILE_Z
    local baseElev = target.workApex * TILE_Z

    local lookup = {}
    for i = 1, #target.placeCells do
        local cell = target.placeCells[i]
        lookup[cell.row] = lookup[cell.row] or {}
        lookup[cell.row][cell.col] = true
    end

    local function inBrush(c, r)
        return lookup[r] ~= nil and lookup[r][c] == true
    end

    -- Draw translucent preview walls first, then caps on top.
    love.graphics.setColor(1, 1, 1, 0.55)
    local dropPx = target.zSpan * TILE_Z
    local wallRows = math.ceil(dropPx / tileH)

    for i = 1, #target.placeCells do
        local c, r = target.placeCells[i].col, target.placeCells[i].row
        if not inBrush(c, r + 1) then
            local hasLeft = inBrush(c - 1, r) and not inBrush(c - 1, r + 1)
            local hasRight = inBrush(c + 1, r) and not inBrush(c + 1, r + 1)
            local wallTopY = r * tileH - baseElev - wallRows * tileH
            for rowIdx = 0, wallRows - 1 do
                local isBottom = (rowIdx == wallRows - 1)
                local wallTile
                if isBottom then
                    wallTile = (hasLeft and hasRight) and "wallBX"
                        or (hasRight and "wallBW" or (hasLeft and "wallBE" or "wallVB"))
                else
                    wallTile = (hasLeft and hasRight) and "wallX"
                        or (hasRight and "wallW" or (hasLeft and "wallE" or "wallV"))
                end
                local quad = TileAtlas.getQuad(mat.wallTileset, wallTile)
                love.graphics.draw(wallSet.image, quad, (c - 1) * tileW, wallTopY + rowIdx * tileH)
            end
        end
    end

    for i = 1, #target.placeCells do
        local c, r = target.placeCells[i].col, target.placeCells[i].row
        local mask = 0
        if inBrush(c, r - 1) then
            mask = mask + 1
        end
        if inBrush(c + 1, r) then
            mask = mask + 2
        end
        if inBrush(c, r + 1) then
            mask = mask + 4
        end
        if inBrush(c - 1, r) then
            mask = mask + 8
        end
        local quad = TileAtlas.getQuad(mat.capTileset, CAP_PREVIEW_MASK[mask])
        love.graphics.draw(capSet.image, quad, (c - 1) * tileW, (r - 1) * tileH - elev)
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
---@param target table
---@return nil
function EditorState:drawBlockRemovePreview(target)
    local mapData = self.realm.mapData
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight

    for i = 1, #target.removeBoxes do
        local box = target.removeBoxes[i]
        local x = (box.col - 1) * tileW
        local y = (box.row - 1) * tileH
        local topY = y - box.top * TILE_Z
        local botY = y - box.bottom * TILE_Z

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

---Draw real dual-grid ghost tiles for terrain placement, or a red vertex outline for terrain erasure.
---@param target table
---@return nil
function EditorState:drawTerrainPreview(target)
    local mapData = self.realm.mapData
    local compiled = self.realm.compiledMap
    local tileW = mapData.tileWidth
    local tileH = mapData.tileHeight
    local elev = target.workApex * TILE_Z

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
                local neighbors = {
                    { vx - 1, vy - 1 },
                    { vx, vy - 1 },
                    { vx, vy },
                    { vx - 1, vy },
                }
                for ni = 1, 4 do
                    local c, r = neighbors[ni][1], neighbors[ni][2]
                    if mapData:inBounds(c, r) then
                        affectedCells[r] = affectedCells[r] or {}
                        affectedCells[r][c] = true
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
                    if MapCompiler.canCellReceiveTerrain(mapData, compiled, c, r, target.workApex) then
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
                        local tileIds = MapCompiler.classifyTerrainMask(mask, tilesetId)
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

---Draw the world-space preview for the active tool.
---@return nil
function EditorState:drawWorldPreview()
    local isRemoving = self.eraseMode
        or (self.activeStroke and self.activeStroke.mode == "remove")
        or Input.isActionDown(Input.ACTION.EDITOR_SECONDARY, Input.CONTEXT.EDITOR)
    local mode = isRemoving and "remove" or "place"
    local target = self:resolveTarget(mode)

    if target.tool == "block" then
        if mode == "remove" then
            self:drawBlockRemovePreview(target)
        else
            self:drawBlockPlacePreview(target)
        end
    elseif target.tool == "terrain" then
        self:drawTerrainPreview(target)
    elseif target.tool == "sticker" and target.inBounds and target.sprite then
        local drawY = target.y - target.apex * TILE_Z
        if mode == "remove" then
            love.graphics.setColor(0.92, 0.42, 0.30, 0.85)
            love.graphics.circle("line", target.x, drawY, ERASE_RADIUS)
        else
            local def = TileAtlas.getSticker(target.sprite)
            love.graphics.setColor(1, 1, 1, 0.6)
            love.graphics.draw(def.image, def.quad, math.floor(target.x - def.width / 2), math.floor(drawY - def.height / 2))
            love.graphics.setColor(0.91, 0.76, 0.44, 0.8)
            love.graphics.circle("line", target.x, drawY, 3)
        end
    elseif (target.tool == "husk" or target.tool == "soul") and target.inBounds then
        local drawY = target.y - target.apex * TILE_Z
        if mode == "remove" then
            love.graphics.setColor(0.92, 0.42, 0.30, 0.85)
            love.graphics.circle("line", target.x, drawY, ERASE_RADIUS)
        else
            -- The ghost sprite itself renders Y-sorted inside `TileRenderer:draw`; draw its anchor tick here.
            love.graphics.setColor(0.91, 0.76, 0.44, 0.9)
            love.graphics.line(target.x - 4, drawY, target.x + 4, drawY)
            love.graphics.line(target.x, drawY - 4, target.x, drawY + 4)
        end
    end
end

---Draw the compact Apollo-styled top HUD bar.
---@return nil
function EditorState:drawHud()
    local screenW = View.getWidth()
    local scale = math.max(1, math.floor(View.getScale() / 2))
    local font = GFonts["ninjaSmall"]
    love.graphics.setFont(font)

    local padX = 8
    local padY = 5
    local lineH = 10 * scale
    local barH = padY * 2 + lineH * 2

    local mapName = self.realm.mapData.name
    local dirtyMark = self.realm:isMapDirty() and "*" or ""
    local toolInfo
    if self.tool == "block" then
        toolInfo = string.format(
            "BLOCK: %s %dx%d z=%d%s",
            self:getCurrentItemLabel(),
            self.brushSpan,
            self.brushSpan,
            self.zSpan,
            self.allowFloating and " FLOAT" or ""
        )
    elseif self.tool == "terrain" then
        toolInfo = string.format(
            "TERRAIN: %s (%s) %dx%d",
            self:getCurrentItemLabel(),
            MapData.TERRAIN_LAYERS[self.terrainLayerIdx] or "floor",
            self.brushSpan,
            self.brushSpan
        )
    else
        toolInfo = string.format("%s: %s", self.tool:upper(), self:getCurrentItemLabel())
    end

    local line1 = string.format(
        "[EDIT%s] %s%s  |  %s  |  APEX: %d (%dpx)  |  UNDO: %d/%d",
        self.eraseMode and " ERASE" or "",
        mapName,
        dirtyMark,
        toolInfo,
        self.workApex,
        self.workApex * TILE_Z,
        #self.undoStack,
        #self.redoStack
    )
    local line2 = "1-5 Tool  [/] Item  Q/E Apex  P Pick  X Erase  -/= Z/Lyr  9/0 Size  F Float  Z/Y Undo  F5 Save  Tab Play"

    love.graphics.setColor(GTheme.colors.backdrop)
    love.graphics.rectangle("fill", 0, 0, screenW, barH)
    love.graphics.setColor(GTheme.colors.sliderFill)
    love.graphics.line(0, barH, screenW, barH)

    love.graphics.setColor(GTheme.colors.textShadow)
    love.graphics.print(line1, padX + 1, padY + 1, 0, scale, scale)
    love.graphics.print(line2, padX + 1, padY + lineH + 1, 0, scale, scale)

    love.graphics.setColor(GTheme.colors.textFocused)
    love.graphics.print(line1, padX, padY, 0, scale, scale)
    love.graphics.setColor(GTheme.colors.text)
    love.graphics.print(line2, padX, padY + lineH, 0, scale, scale)

    if self.statusMessage ~= "" then
        local toastW = font:getWidth(self.statusMessage) * scale
        local toastX = screenW - toastW - padX
        love.graphics.setColor(GTheme.colors.textShadow)
        love.graphics.print(self.statusMessage, toastX + 1, padY + 1, 0, scale, scale)
        love.graphics.setColor(GTheme.colors.sliderFill)
        love.graphics.print(self.statusMessage, toastX, padY, 0, scale, scale)
    end
end

---Render the working-plane grid, tool preview, and compact editor HUD on top of the live Realm.
---@return nil
function EditorState:draw()
    Util.safeDraw(function()
        Lens.attach(0, 0, View.getWidth(), View.getHeight(), true)
        if self.showGrid then
            self:drawWorkingGrid()
        end
        self:drawWorldPreview()
        Lens.detach()

        self:drawHud()
    end)
end

---Create a new `EditorState` targeting `realm`.
---@param realm Realm
---@return EditorState
function EditorState.new(realm)
    assert(realm and realm.mapData, "EditorState requires a Realm with a loaded custom MapData")
    local self = BaseState.new(EditorState)
    self.stateName = EditorState.STATE_NAME
    self.inputContext = Input.CONTEXT.EDITOR
    self.realm = realm

    self.workApex = 0
    self.tool = "block"
    self.materials = TileAtlas.listMaterials()
    self.stickers = TileAtlas.listStickers()
    self.huskIds = sortedKeys(HuskRegistry)
    self.soulIds = sortedKeys(SoulRegistry)
    self.terrainTypes = TileAtlas.listTerrainTypes()

    self.materialIdx = 1
    self.stickerIdx = 1
    self.huskIdx = 1
    self.soulIdx = 1
    self.terrainIdx = 1
    self.terrainLayerIdx = 1

    self.brushSpan = 1
    self.zSpan = 2
    self.allowFloating = false
    self.eraseMode = false
    self.showGrid = true

    self.camX = 0
    self.camY = 0
    self.undoStack = {}
    self.redoStack = {}
    self.activeStroke = nil
    self.ghostCache = {}
    self.statusMessage = ""
    self.statusTimer = 0

    return self
end

return EditorState
