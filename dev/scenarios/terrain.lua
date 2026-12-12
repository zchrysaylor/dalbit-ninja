---Terrain, cliff polish, and surface-mask shadow verification scenario:
---Tests cap grouping (union-find), stage-2 concave inner corners (`capXc*`), `capBacking` underlays,
---`joinWalls` across stepped cliffs, GPU `SurfaceMask` shadow clipping at ledges (standing & jumping),
---height-aware dual-grid terrain paint (ground + elevated + underlay + multi-layer),
---wall-face picking (`P`), Editor Paint Tool (`5`) drag-stroke/undo/redo, and terrain save/reload parity.

local function renderRealmToImageData(realm)
    local w, h = View.getWidth(), View.getHeight()
    local canvas = love.graphics.newCanvas(w, h)
    love.graphics.push("all")
    love.graphics.setCanvas(canvas)
    realm:draw()
    love.graphics.pop()
    local data = canvas:newImageData()
    canvas:release()
    return data
end

local function worldToCanvasPixel(wx, wy)
    -- Offscreen canvas created via `newCanvas(w, h)` has `dpiscale = 1`.
    local offsetX, offsetY, invScale = Lens.getShaderTransform()
    local dpi = love.graphics.getDPIScale()
    local camScale = 1 / (invScale * dpi)
    return math.floor((wx - offsetX) * camScale), math.floor((wy - offsetY) * camScale)
end

local function buildPolishMapDef()
    return {
        version = 1,
        width = 24,
        height = 16,
        tileWidth = 16,
        tileHeight = 16,
        defaultSpawn = { x = 120, y = 148, apex = 0 },
        groundBlock = "sod",
        blocks = {
            -- 1. Plus/cross-shaped sod plateau at apex 4: exercises all 4 concave inner corners (capXcNW/NE/SW/SE)
            { x = 5, y = 3, xSpan = 3, ySpan = 2, zSpan = 4, type = "sod" },
            { x = 3, y = 5, xSpan = 7, ySpan = 2, zSpan = 4, type = "sod" },
            { x = 5, y = 7, xSpan = 3, ySpan = 2, zSpan = 4, type = "sod" },

            -- 2. Cap grouping (union-find): floating sod extension (base=2, apex=4) attached east of cross plateau
            -- Different base forces a separate cluster, while same apex+capTileset merges into one cap group.
            { x = 10, y = 5, xSpan = 2, ySpan = 2, z = 2, zSpan = 2, type = "sod" },

            -- 3. L-shaped lower sod plateau (apex=2) wrapping a taller sod block (apex=4) on west and south
            -- Exercises `capBacking` underlay + compressed underlay terrain paint.
            { x = 13, y = 4, xSpan = 4, ySpan = 4, zSpan = 2, type = "sod" },
            { x = 15, y = 4, xSpan = 2, ySpan = 2, z = 2, zSpan = 2, type = "sod" },

            -- 4. Stepped cliffs of different heights side-by-side at row 12 (cols 14..16): exercises `joinWalls`
            { x = 14, y = 11, xSpan = 1, ySpan = 2, zSpan = 4, type = "clay" },
            { x = 15, y = 11, xSpan = 1, ySpan = 2, zSpan = 2, type = "clay" },
            { x = 16, y = 11, xSpan = 1, ySpan = 2, zSpan = 3, type = "clay" },

            -- 5. Stone L-shaped plateau at cols 19..22, rows 4..7 (tests stone `capXc*` too)
            { x = 19, y = 4, xSpan = 4, ySpan = 2, zSpan = 3, type = "stone" },
            { x = 21, y = 6, xSpan = 2, ySpan = 2, zSpan = 3, type = "stone" },
        },
        terrain = {
            -- Ground-level dirt path (z=0, floor) + diagonal saddle vertices
            { vx = 4, vy = 11, vxSpan = 4, vySpan = 2, type = "dirt" },
            { vx = 8, vy = 10, vxSpan = 1, vySpan = 1, type = "dirt" },
            { vx = 9, vy = 11, vxSpan = 2, vySpan = 2, type = "dirt" },
            -- Multi-layer accent sand overlapping dirt at z=0
            { vx = 5, vy = 11, vxSpan = 2, vySpan = 1, layer = "accent", type = "sand" },
            -- Elevated dirt paint on cross plateau top (apex=4)
            { vx = 6, vy = 6, vxSpan = 2, vySpan = 2, z = 4, type = "dirt" },
            -- Dirt paint over empty air at z=4 (must emit NO tile because no surface exists at col 2 row 12)
            { vx = 2, vy = 12, z = 4, type = "dirt" },
            -- Dirt paint on lower L-plateau (apex=2) extending under taller block's south wall via `capBacking`
            { vx = 15, vy = 6, vxSpan = 2, vySpan = 2, z = 2, type = "dirt" },
        },
        layers = {
            ground = {},
            overhead = {},
        },
        stickers = {
            { sprite = "flowers", x = 98, y = 114, apex = 4 },
        },
        spawns = {
            husks = {
                { id = "pointChest", x = 104, y = 104, apex = 4 },
            },
            souls = {},
            warps = {},
            barriers = {},
        },
    }
end

---@param s scenario
return function(s)
    local realm = s.realm()
    local player = s.player()

    local function placeAtHeight(vessel, x, y, elevation)
        s.place(vessel, x, y)
        vessel.elevation = elevation or 0
        vessel.z = 0
        vessel.vz = 0
        vessel.isAirborne = false
        Height.wake(vessel)
        Height.updateFooting(vessel, realm.mapQuery)
    end

    local mapData = MapData.new(buildPolishMapDef(), "terrain-test")
    realm:replaceMapData(mapData, { markClean = true })
    local compiled = realm.compiledMap
    local mapQuery = realm.mapQuery
    s.wait(2)

    -- 1. Verify all 4 stage-2 concave inner corners (`capXcNW/NE/SW/SE`) emitted
    local foundCapXc = {}
    for i = 1, #compiled.elevatedTiles do
        local tile = compiled.elevatedTiles[i]
        if
            tile.tileId == "capXcNW"
            or tile.tileId == "capXcNE"
            or tile.tileId == "capXcSW"
            or tile.tileId == "capXcSE"
        then
            foundCapXc[tile.tileId] = (foundCapXc[tile.tileId] or 0) + 1
        end
    end
    s.expect(
        (foundCapXc.capXcNW or 0) >= 1
            and (foundCapXc.capXcNE or 0) >= 1
            and (foundCapXc.capXcSW or 0) >= 1
            and (foundCapXc.capXcSE or 0) >= 1,
        string.format(
            "stage-2 concave inner corners emitted (NW=%d NE=%d SW=%d SE=%d)",
            foundCapXc.capXcNW or 0,
            foundCapXc.capXcNE or 0,
            foundCapXc.capXcSW or 0,
            foundCapXc.capXcSE or 0
        )
    )

    -- 2. Verify cap grouping (union-find) merged solid cross plateau + floating extension at apex 4
    local solidApex, solidCid = mapQuery:surfaceAt(9, 5, 4)
    local floatApex, floatCid = mapQuery:surfaceAt(10, 5, 4)
    s.expect(
        solidApex == 4 and floatApex == 4 and solidCid ~= nil and floatCid ~= nil and solidCid ~= floatCid,
        string.format(
            "solid (%s) and floating (%s) sod blocks are distinct clusters",
            tostring(solidCid),
            tostring(floatCid)
        )
    )
    s.expect(
        compiled.clusterCapGroup[solidCid] == compiled.clusterCapGroup[floatCid],
        string.format(
            "cap grouping merges same-apex same-cap clusters (%d == %d)",
            compiled.clusterCapGroup[solidCid],
            compiled.clusterCapGroup[floatCid]
        )
    )

    -- 3. Verify `capBacking` underlay + compressed underlay terrain paint in L-wrapped taller block
    local backingCount = 0
    local underlayTerrainCount = 0
    for i = 1, #compiled.elevatedTiles do
        local t = compiled.elevatedTiles[i]
        if t.layer == "capBacking" and t.isCapUnderlay then
            backingCount = backingCount + 1
        end
    end
    for i = 1, #compiled.elevatedTerrain do
        local t = compiled.elevatedTerrain[i]
        if t.isCapUnderlay and t.typePriority > 0.005 and t.typePriority < 0.01 then
            underlayTerrainCount = underlayTerrainCount + 1
        end
    end
    s.expect(backingCount >= 2, string.format("emitted capBacking underlays (%d >= 2)", backingCount))
    s.expect(
        underlayTerrainCount >= 1,
        string.format("emitted compressed underlay terrain on capBacking (%d >= 1)", underlayTerrainCount)
    )

    -- 4. Verify `joinWalls` merged shared bottom row across stepped cliffs (cols 14..16, row 12)
    local wallByColRow = {}
    for i = 1, #compiled.elevatedTiles do
        local t = compiled.elevatedTiles[i]
        if t.layer == "side" and t.sortY == 12 * 16 then
            local col = math.floor(t.x / 16) + 1
            wallByColRow[col] = wallByColRow[col] or {}
            wallByColRow[col][#wallByColRow[col] + 1] = t
        end
    end
    local function findBottomWallTile(list)
        local best = nil
        for i = 1, #(list or {}) do
            if not best or list[i].y > best.y then
                best = list[i]
            end
        end
        return best and best.tileId or nil
    end
    local c14Bot = findBottomWallTile(wallByColRow[14])
    local c15Bot = findBottomWallTile(wallByColRow[15])
    local c16Bot = findBottomWallTile(wallByColRow[16])
    s.expect(
        c14Bot == "wallBW" and c15Bot == "wallBX" and c16Bot == "wallBE",
        string.format(
            "joinWalls merged stepped cliff bases (14=%s 15=%s 16=%s)",
            tostring(c14Bot),
            tostring(c15Bot),
            tostring(c16Bot)
        )
    )

    -- 5. Verify dual-grid terrain emitted on ground + elevated plateau and skipped empty air
    local airPaintCount = 0
    for i = 1, #compiled.elevatedTerrain do
        local t = compiled.elevatedTerrain[i]
        local col = math.floor(t.x / 16) + 1
        local row = math.floor((t.y + t.elevation) / 16) + 1
        if col <= 2 and row >= 11 then
            airPaintCount = airPaintCount + 1
        end
    end
    s.expect(
        #compiled.flatGroundTerrain > 0,
        string.format("emitted ground dual-grid terrain (%d tiles)", #compiled.flatGroundTerrain)
    )
    s.expect(
        #compiled.elevatedTerrain > 0,
        string.format("emitted elevated dual-grid terrain (%d tiles)", #compiled.elevatedTerrain)
    )
    s.expect(airPaintCount == 0, "unsupported elevated terrain vertex over empty air emitted 0 tiles")

    -- Capture showcase overview screenshots of concave corners, cap grouping, dirt paths, L-wrap & stepped cliffs
    placeAtHeight(player, 112, 168, 0)
    Lens.panTo(116, 108, mapData)
    s.wait(2)
    s.screenshot("overview-concave-and-terrain")
    s.wait()

    placeAtHeight(player, 240, 212, 0)
    Lens.panTo(268, 108, mapData)
    s.wait(2)
    s.screenshot("lwrap-and-stepped-cliffs")
    s.wait()

    -- 6. GPU SurfaceMask shadow clipping pixel check at south cliff edge of cross plateau (col 6, row 8, apex 4)
    -- South cap edge of row 8 at apex 4 is visual Y = 8*16 - 32 = 96.
    -- Put player at (88, 126) on apex 4 -> shadow center visual Y = 126 + 3 - 32 = 97
    -- (top half on cap y <= 95, bottom half hanging over cliff wall y >= 97).
    local edgeX, edgeY = 88, 126

    -- Baseline render with player out of the way
    placeAtHeight(player, 32, 224, 0)
    Lens.panTo(edgeX, edgeY - 32, mapData)
    s.wait(2)
    local baselineImg = renderRealmToImageData(realm)

    -- Render with player standing on the south ledge of apex 4
    placeAtHeight(player, edgeX, edgeY, 4 * TILE_Z)
    Lens.panTo(edgeX, edgeY - 32, mapData)
    s.wait(2)
    s.screenshot("ledge-shadow-masked")
    s.wait()

    local maskedImg = renderRealmToImageData(realm)
    realm.tileRenderer:setShadowMaskEnabled(false)
    local unmaskedImg = renderRealmToImageData(realm)
    realm.tileRenderer:setShadowMaskEnabled(true)

    -- Sample on cliff wall 2px below south cap edge (visual Y = 98) and on cap 2px above (visual Y = 94)
    local wallSx, wallSy = worldToCanvasPixel(edgeX, 98)
    local capSx, capSy = worldToCanvasPixel(edgeX, 94)

    local br, bg, bb = baselineImg:getPixel(wallSx, wallSy)
    local mr, mg, mb = maskedImg:getPixel(wallSx, wallSy)
    local ur, ug, ub = unmaskedImg:getPixel(wallSx, wallSy)
    local wallSpillWhenUnmasked = math.abs(br - ur) + math.abs(bg - ug) + math.abs(bb - ub) > 0.02
    local wallCleanWhenMasked = math.abs(br - mr) + math.abs(bg - mg) + math.abs(bb - mb) < 0.004

    local cbr, cbg, cbb = baselineImg:getPixel(capSx, capSy)
    local cmr, cmg, cmb = maskedImg:getPixel(capSx, capSy)
    local capHasShadow = math.abs(cbr - cmr) + math.abs(cbg - cmg) + math.abs(cbb - cmb) > 0.02

    s.expect(wallSpillWhenUnmasked, "unmasked shadow spills onto cliff wall below ledge")
    s.expect(wallCleanWhenMasked, "SurfaceMask shadow shader clips shadow cleanly off cliff wall")
    s.expect(capHasShadow, "SurfaceMask shadow shader keeps shadow visible on plateau cap")

    baselineImg:release()
    maskedImg:release()
    unmaskedImg:release()

    -- Jump near ledge and capture airborne clipped shadow screenshot
    s.tap(KEY_JUMP)
    s.wait(10)
    s.screenshot("ledge-jump-shadow")
    s.wait(30)

    -- 7. Editor wall-face picking (`P`) and Terrain Paint Tool (`5`)
    s.tap(KEY_EDITOR)
    s.wait(2)
    local editor = GStateStack:peek() --[[@as EditorState]]
    s.expect(editor ~= nil and editor.stateName == EditorState.STATE_NAME, "entered EditorState")

    -- Pick on exposed cliff wall face at col 6, row 8 (visual X=88, visual Y=112 inside [96, 128) wall of apex 4)
    editor.camX, editor.camY = Lens.panTo(120, 140, mapData)
    s.wait(1)
    s.aim(88, 112)
    s.tap("p")
    s.wait(1)
    s.expect(editor.workApex == 4, string.format("wall-face pick sets workApex=4 (got %d)", editor.workApex))

    -- Pick on ground (visual X=88, visual Y=152 -> ground apex 0)
    s.aim(88, 152)
    s.tap("p")
    s.wait(1)
    s.expect(editor.workApex == 0, string.format("ground pick sets workApex=0 (got %d)", editor.workApex))

    -- Switch to Terrain tool (`5`) and verify shared receiver check (compiler == preview == commit)
    s.tap("5")
    s.wait(1)
    s.expect(editor.tool == "terrain", "key 5 selects terrain paint tool")

    -- Shared receiver helper agrees on L-wrap capBacking cell (15, 5, z=2), covered cell (15, 4, z=2), and air (2, 12, z=4)
    s.expect(
        realm.mapQuery:canCellReceiveTerrain(15, 5, 2),
        "canCellReceiveTerrain accepts capBacking underlay cell (15, 5, z=2)"
    )
    s.expect(
        not realm.mapQuery:canCellReceiveTerrain(15, 4, 2),
        "canCellReceiveTerrain rejects covered cell without capBacking (15, 4, z=2)"
    )
    s.expect(not realm.mapQuery:canCellReceiveTerrain(2, 12, 4), "canCellReceiveTerrain rejects open air (2, 12, z=4)")

    -- Attempting to paint over open air at workApex=4 must neither preview nor commit invisible paint
    editor.workApex = 4
    s.aim(16, 176 - 4 * TILE_Z) -- ground (16, 176) -> vertex (vx=2, vy=12) over open air
    s.wait(1)
    local airTarget = editor:resolveTarget("place")
    s.expect(
        #airTarget.vertices == 0 and #airTarget.blockedVertices == 1,
        "terrain target over empty air at workApex=4 has 0 placeable vertices and 1 blocked vertex"
    )
    s.tap(MOUSE_PRIMARY, 2)
    s.wait(2)
    s.expect(
        not realm:isMapDirty() and #editor.undoStack == 0,
        "clicking terrain brush over empty air writes nothing and leaves map clean"
    )

    -- Return to workApex=0 and hover vertex (vx=6, vy=14) -> world (80, 208) for preview screenshot
    editor.workApex = 0
    s.aim(80, 208)
    s.wait(2)
    s.screenshot("editor-terrain-preview")
    s.wait()

    local collider, query = realm.blockColliders[1], realm.mapQuery
    -- Drag-paint 3 ground vertices (vx=6..8, vy=14) in one coalesced stroke
    s.press(MOUSE_PRIMARY)
    s.wait(2)
    s.aim(96, 208)
    s.wait(2)
    s.aim(112, 208)
    s.wait(2)
    s.release(MOUSE_PRIMARY)
    s.wait(2)

    s.expect(
        realm.mapData:getTerrainVertex(6, 14, 0, "floor") == "dirt"
            and realm.mapData:getTerrainVertex(7, 14, 0, "floor") == "dirt"
            and realm.mapData:getTerrainVertex(8, 14, 0, "floor") == "dirt",
        "terrain drag stroke painted all 3 vertices"
    )
    s.expect(
        #editor.undoStack == 1,
        string.format("terrain drag coalesced into 1 undo entry (got %d)", #editor.undoStack)
    )
    s.expect(realm:isMapDirty(), "terrain edit marks map dirty")

    -- Verify serialize -> reload preserves identical blocks + terrain occupancy
    local serialized = realm.mapData:serialize()
    local chunk, err = loadstring(serialized)
    s.expect(chunk ~= nil, "serialized map with terrain is valid Lua: " .. tostring(err))
    local reloaded = MapData.new(chunk(), "terrain-test")
    local same, reason = realm.mapData:hasSameOccupancy(reloaded)
    s.expect(same, "terrain save/reload preserves identical occupancy: " .. tostring(reason))
    s.expect(reloaded:serialize() == serialized, "terrain serialization is deterministic across reload")

    -- Undo reverts all 3 painted vertices in 1 step and clears dirty flag; Redo restores them
    s.tap("z")
    s.wait(2)
    s.expect(
        realm.mapData:getTerrainVertex(6, 14, 0, "floor") == nil
            and realm.mapData:getTerrainVertex(7, 14, 0, "floor") == nil
            and realm.mapData:getTerrainVertex(8, 14, 0, "floor") == nil,
        "single undo reverted entire terrain drag stroke"
    )
    s.expect(not realm:isMapDirty(), "undoing terrain stroke clears dirty flag")

    s.tap("y")
    s.wait(2)
    s.expect(realm.mapData:getTerrainVertex(7, 14, 0, "floor") == "dirt", "redo restored terrain drag stroke")
    s.expect(
        realm.mapQuery == query and realm.blockColliders[1] == collider and query.mapData == realm.mapData,
        "terrain stroke, undo and redo reuse geometry and track current data"
    )

    -- Clean exit
    s.tap(KEY_EDITOR)
    s.wait(2)
end
