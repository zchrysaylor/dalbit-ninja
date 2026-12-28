local BaseState = require("src.state.BaseState")
local blockTool = require("src.state.game.editor.blockTool")
local terrainTool = require("src.state.game.editor.terrainTool")
local stickerTool = require("src.state.game.editor.stickerTool")
local spawnTool = require("src.state.game.editor.spawnTool")

---@alias EditorTool "block"|"sticker"|"husk"|"soul"|"terrain"
---@alias EditorStrokeMode "place"|"remove"
---@alias EditorTarget BlockEditorTarget|TerrainEditorTarget|StickerEditorTarget|SpawnEditorTarget

---@alias EditorSnapshot {tool: EditorTool, map: MapDef}

---@class EditorStroke
---@field mode EditorStrokeMode
---@field preSnapshot EditorSnapshot Plain `MapData:toTable()` snapshot captured before the stroke began.
---@field mutated boolean True once at least one mutation succeeded during this stroke.
---@field lastTargetKey? string Last applied anchor key so stationary drags do not re-apply.

---@class EditorGhostRecord
---@field vessel Vessel Inert visual-only Husk/Soul instance rendered through `TileRenderer`.
---@field bodyOffsetY number `vessel.y - anchorY` offset captured at spawn time.

---In-game live tilemap editor pushed onto `GStateStack` over `PlayState`.
---Pauses gameplay while `Realm` continues rendering underneath. Delegates tool-specific target
---resolution, commits, previews, and palette cycling to per-tool objects under `editor/`.
---@class EditorState : BaseState
---@field inputContext InputContext
---@field realm Realm Active realm being edited.
---@field workApex integer Current editing plane height in `TILE_Z` steps.
---@field tool EditorTool Active tool (`"block"`, `"sticker"`, `"husk"`, `"soul"`, `"terrain"`).
---@field tools table<EditorTool, table> Registered tool handlers keyed by `EditorTool`.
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
---@field brushSpan integer Block/terrain footprint width & height in cells (`1..5`).
---@field zSpan integer Block thickness in `TILE_Z` steps (`1..8`).
---@field allowFloating boolean Whether blocks can be placed without support underneath.
---@field eraseMode boolean When true, hover previews removal and left-click removes instead of placing.
---@field showGrid boolean Whether to draw the working-plane tile grid.
---@field camX number Free-pan camera X in world pixels.
---@field camY number Free-pan camera Y in world pixels.
---@field undoStack EditorSnapshot[] Plain `MapDef` table snapshots for undo.
---@field redoStack EditorSnapshot[] Plain `MapDef` table snapshots for redo.
---@field activeStroke EditorStroke? Currently held click-or-drag stroke.
---@field ghostCache table<string, EditorGhostRecord> Cached inert Vessels for real sorted spawn ghosts.
---@field statusMessage string Brief status feedback shown in the compact HUD.
---@field statusTimer number Seconds remaining to show `statusMessage`.
local EditorState = {}
EditorState.__index = EditorState
setmetatable(EditorState, { __index = BaseState })

---@type string
EditorState.STATE_NAME = "editor"

local PAN_SPEED = 160
local MAX_BRUSH_SPAN = 5
local MAX_WORK_APEX = 12
local MAX_UNDO_DEPTH = 64
local STATUS_DURATION = 2.0

---Snap a coordinate to the nearest multiple of `step`.
---@param value number
---@param step number
---@return number
function EditorState.snapValue(value, step)
    return math.floor(value / step + 0.5) * step
end

---Cycle a 1-based index within `1..count`.
---@param idx integer
---@param delta integer
---@param count integer
---@return integer
function EditorState.wrapIndex(idx, delta, count)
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

---Return the active tool handler object.
---@return table
function EditorState:getActiveTool()
    return assert(self.tools[self.tool], "Unknown editor tool: " .. tostring(self.tool))
end

---Return the currently selected block material descriptor.
---@return {type: string, variant: integer, label: string}
function EditorState:getCurrentMaterial()
    return self.materials[self.materialIdx]
end

---Return the currently selected item label for the active tool.
---@return string
function EditorState:getCurrentItemLabel()
    return self:getActiveTool().label(self)
end

---Return (or lazily create) a cached inert real Husk/Soul instance for sorted ghost previews.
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
        vessel = HuskSpawner.spawnInert(obj)
    else
        vessel = SoulSpawner.spawnInert(obj)
    end
    if not vessel then
        return nil
    end

    local record = { vessel = vessel, bodyOffsetY = vessel.y }
    self.ghostCache[key] = record
    return record
end

---Destroy all cached preview ghost Vessels and clear the realm's active ghost pointer.
---@return nil
function EditorState:destroyGhosts()
    if self.realm then
        self.realm:setEditorGhost(nil)
    end
    for key, record in pairs(self.ghostCache) do
        record.vessel:destroy()
        self.ghostCache[key] = nil
    end
end

---Compute the shared target descriptor for both preview and commit from the current cursor position.
---Guarantees preview and commit operate on the exact same cells/coordinates.
---@param mode EditorStrokeMode
---@return EditorTarget target
function EditorState:resolveTarget(mode)
    local worldX, worldY = Lens.getMouseWorldPosition()
    local groundX = worldX
    local groundY = worldY + Height.toPixels(self.workApex)
    return self:getActiveTool().resolve(self, mode, groundX, groundY)
end

---Commit a resolved target against `self.realm.mapData` and rebuild geometry/spawns as needed.
---@param target EditorTarget
---@return boolean mutated
function EditorState:commitTarget(target)
    local handler = assert(self.tools[target.tool], "Unknown editor tool: " .. tostring(target.tool))
    if not handler.commit(self, target) then
        return false
    end
    self.realm:refreshEdit(target.tool)
    return true
end

---Push a pre-edit `MapDef` snapshot onto the undo stack, capping stack depth.
---@param snapshot EditorSnapshot
---@return nil
function EditorState:pushUndoSnapshot(snapshot)
    self.undoStack[#self.undoStack + 1] = snapshot
    if #self.undoStack > MAX_UNDO_DEPTH then
        table.remove(self.undoStack, 1)
    end
    self.redoStack = {}
end

local function restore(editor, from, to, action)
    local snapshot = table.remove(from)
    if not snapshot then
        editor:setStatus("Nothing to " .. action:lower())
        return false
    end
    local realm = editor.realm
    to[#to + 1] = { tool = snapshot.tool, map = realm.mapData:toTable() }
    realm.mapData = MapData.new(snapshot.map, realm.mapData.name)
    realm:refreshEdit(snapshot.tool)
    editor:setStatus(action)
    return true
end

---Revert the most recent edit stroke from the undo stack.
---@return boolean undone
function EditorState:undo()
    self:endStroke()
    return restore(self, self.undoStack, self.redoStack, "Undo")
end

---Reapply the most recently undone edit stroke from the redo stack.
---@return boolean redone
function EditorState:redo()
    self:endStroke()
    return restore(self, self.redoStack, self.undoStack, "Redo")
end

---Begin a coalesced click-or-drag edit stroke.
---@param mode EditorStrokeMode
---@return nil
function EditorState:beginStroke(mode)
    self:endStroke()
    self.activeStroke = {
        mode = mode,
        preSnapshot = { tool = self.tool, map = self.realm.mapData:toTable() },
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

    if self.tool ~= stroke.preSnapshot.tool then
        self:endStroke()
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
    local picked = self.realm.mapQuery and self.realm.mapQuery:pickSurfaceAt(worldX, worldY) or nil
    if not picked then
        self:setStatus("No surface under cursor")
        return false
    end

    self.workApex = picked.apex
    local kindTag = picked.wallFace and " (wall)" or ""
    self:setStatus(string.format("Picked apex %d (%dpx)%s", picked.apex, Height.toPixels(picked.apex), kindTag))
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

---Sync the live editor preview ghost for the active tool (or clear it when the tool has no ghost).
---@return nil
function EditorState:syncEditorGhost()
    local handler = self:getActiveTool()
    if handler.syncGhost then
        handler.syncGhost(self)
    else
        self.realm:setEditorGhost(nil)
    end
end

---Called when this state becomes active.
---@param opts? table
---@return nil
function EditorState:enterState(opts)
    self.camX, self.camY = Lens.getPosition()
    self.workApex = Height.fromPixels(self.realm.player.elevation)
    self:syncEditorGhost()
end

---Called when this state is popped: finalize any stroke, destroy ghosts, and snap camera back to player.
---@return nil
function EditorState:exitState()
    self:endStroke()
    self:destroyGhosts()
    Lens.snapTo(self.realm.player, self.realm.mapQuery)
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

    local tool = self:getActiveTool()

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
        tool.cycleItem(self, delta)
    elseif action == Input.ACTION.EDITOR_ZSPAN_DOWN or action == Input.ACTION.EDITOR_ZSPAN_UP then
        local delta = action == Input.ACTION.EDITOR_ZSPAN_UP and 1 or -1
        if tool.adjustSecondary then
            tool.adjustSecondary(self, delta)
        else
            blockTool.adjustSecondary(self, delta)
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

---Advance free camera panning, active drag strokes, ghost preview placement, and status toast.
---@param dt number
---@return nil
function EditorState:update(dt)
    local dirX, dirY, isMoving = Input.getDirection()
    if isMoving then
        self.camX, self.camY =
            Lens.panTo(self.camX + dirX * PAN_SPEED * dt, self.camY + dirY * PAN_SPEED * dt, self.realm.mapQuery)
    end

    if self.activeStroke then
        local primaryActive = Input.isActionDown(Input.ACTION.EDITOR_PRIMARY, Input.CONTEXT.EDITOR)
        local secondaryActive = Input.isActionDown(Input.ACTION.EDITOR_SECONDARY, Input.CONTEXT.EDITOR)
        if not primaryActive and not secondaryActive then
            self:endStroke()
        elseif self:getActiveTool().supportsDrag then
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
    local shiftY = -Height.toPixels(self.workApex)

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

    love.graphics.setColor(0.91, 0.76, 0.44, 0.55)
    love.graphics.rectangle("line", 0, shiftY, mapW, mapH)
end

---Draw the world-space preview for the active tool.
---@return nil
function EditorState:drawWorldPreview()
    local isRemoving = self.eraseMode
        or (self.activeStroke and self.activeStroke.mode == "remove")
        or Input.isActionDown(Input.ACTION.EDITOR_SECONDARY, Input.CONTEXT.EDITOR)
    local mode = isRemoving and "remove" or "place"
    local target = self:resolveTarget(mode)
    self:getActiveTool().drawPreview(self, target)
end

---Draw the compact Apollo-styled top HUD bar.
---@return nil
function EditorState:drawHud()
    local screenW = View.getWidth()
    local hudScale = math.max(1.8, View.getScale() * 0.55)
    local font = Fonts.get("small", hudScale)
    love.graphics.setFont(font)

    local padX = math.max(6, math.floor(1.6 * View.getScale() + 0.5))
    local padY = math.max(4, math.floor(1.0 * View.getScale() + 0.5))
    local lineH = math.ceil(font:getHeight() * 1.15)
    local barH = padY * 2 + lineH * 2

    local mapName = self.realm.mapData.name
    local dirtyMark = self.realm:isMapDirty() and "*" or ""
    local toolInfo = self:getActiveTool().hudSummary(self)

    local line1 = string.format(
        "[EDIT%s] %s%s  |  %s  |  APEX: %d (%dpx)  |  UNDO: %d/%d",
        self.eraseMode and " ERASE" or "",
        mapName,
        dirtyMark,
        toolInfo,
        self.workApex,
        Height.toPixels(self.workApex),
        #self.undoStack,
        #self.redoStack
    )
    local line2 =
        "1-5 Tool  [/] Item  Q/E Apex  P Pick  X Erase  -/= Z/Lyr  9/0 Size  F Float  Z/Y Undo  F5 Save  Tab Play"

    love.graphics.setColor(GTheme.colors.backdrop)
    love.graphics.rectangle("fill", 0, 0, screenW, barH)
    love.graphics.setColor(GTheme.colors.editorAccent)
    love.graphics.line(0, barH, screenW, barH)

    local shadow = math.max(1, math.floor(hudScale * 0.5))
    love.graphics.setColor(GTheme.colors.textShadow)
    love.graphics.print(line1, padX + shadow, padY + shadow)
    love.graphics.print(line2, padX + shadow, padY + lineH + shadow)

    love.graphics.setColor(GTheme.colors.textFocused)
    love.graphics.print(line1, padX, padY)
    love.graphics.setColor(GTheme.colors.text)
    love.graphics.print(line2, padX, padY + lineH)

    if self.statusMessage ~= "" then
        local toastW = font:getWidth(self.statusMessage)
        local toastX = math.floor(screenW - toastW - padX)
        love.graphics.setColor(GTheme.colors.textShadow)
        love.graphics.print(self.statusMessage, toastX + shadow, padY + shadow)
        love.graphics.setColor(GTheme.colors.editorAccent)
        love.graphics.print(self.statusMessage, toastX, padY)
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
    self.tools = {
        block = blockTool,
        terrain = terrainTool,
        sticker = stickerTool,
        husk = spawnTool.new("husk"),
        soul = spawnTool.new("soul"),
    }

    self.materials = TileAtlas.listMaterials()
    self.stickers = TileAtlas.listStickers()
    self.huskIds = {}
    for _, id in ipairs(Util.sortedKeys(HuskRegistry)) do
        if not HuskRegistry[id].hiddenInEditor then
            self.huskIds[#self.huskIds + 1] = id
        end
    end
    self.soulIds = Util.sortedKeys(SoulRegistry)
    self.terrainTypes = TileAtlas.listTerrainTypes()

    self.materialIdx = 1
    self.stickerIdx = 1
    self.huskIdx = 1
    self.soulIdx = 1
    self.terrainIdx = 1
    for i, terrainType in ipairs(self.terrainTypes) do
        if terrainType == "dirt" then
            self.terrainIdx = i
            break
        end
    end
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
