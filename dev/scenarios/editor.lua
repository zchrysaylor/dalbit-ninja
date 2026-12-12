---Live EditorState checks:
---working height & surface picking, block place/remove preview matching commit,
---deep-compare dirty tracking, coalesced drag undo/redo, lifting an actor when placing
---a block on them, making an actor fall when removing the block beneath them,
---sticker and Husk/Soul spawn tools with real sorted ghosts, and dev-mode save round-trip.
---@param s scenario
return function(s)
    local realm = s.realm()
    local player = s.player()

    realm:loadMap("test-plateau")
    s.wait(2)

    local function placeAtHeight(vessel, x, y, elevation)
        s.place(vessel, x, y)
        vessel.elevation = elevation or 0
        vessel.z = 0
        vessel.vz = 0
        vessel.isAirborne = false
        Height.wake(vessel)
        realm:refreshVesselSupport(vessel)
    end

    local function editor()
        return GStateStack:peek() --[[@as EditorState]]
    end

    -- 1. Open EditorState over PlayState and verify world pauses
    placeAtHeight(player, 128, 168, 0)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)

    s.tap(KEY_EDITOR)
    s.wait(2)
    s.expect(GStateStack:isTop(EditorState.STATE_NAME), "Tab pushes EditorState over PlayState")

    local frozenX = player.x
    s.press(KEY_RIGHT)
    s.wait(8)
    s.release(KEY_RIGHT)
    s.expect(player.x == frozenX, "PlayState stays paused while EditorState is open (WASD pans camera instead)")

    -- Re-center editor camera cleanly over the plateau
    editor().camX, editor().camY = Lens.panTo(128, 136, realm.mapQuery)
    s.wait(1)

    -- 2. Surface picking snaps workApex to visible surface under cursor
    -- Main plateau top at cell (8, 7) -> ground (120, 104), projected (120, 104 - 32 = 72)
    s.aim(120, 72)
    s.tap("p")
    s.wait(1)
    s.expect(
        editor().workApex == 4,
        string.format("surface picking snaps workApex to plateau top (workApex=%d)", editor().workApex)
    )

    -- Ground cell (4, 13) -> ground (56, 200)
    s.aim(56, 200)
    s.tap("p")
    s.wait(1)
    s.expect(
        editor().workApex == 0,
        string.format("surface picking snaps workApex to ground (workApex=%d)", editor().workApex)
    )

    -- 3. Preview matches commit, and placing + removing the same block clears dirty state
    s.expect(not realm:isMapDirty(), "newly loaded map starts clean")
    s.aim(56, 200)
    s.wait(1)
    local placePreview = editor():resolveTarget("place")
    s.expect(
        #placePreview.placeCells == 1 and placePreview.placeCells[1].col == 4 and placePreview.placeCells[1].row == 13,
        "block place preview targets expected cell (4, 13)"
    )
    s.screenshot("block-preview")
    s.wait()

    s.tap(MOUSE_PRIMARY, 2)
    s.wait(2)
    local cellAfterPlace = realm.mapData:getCell(4, 13)
    s.expect(
        cellAfterPlace ~= nil and cellAfterPlace.apex == 2 and realm:isMapDirty(),
        string.format(
            "placing block commits previewed interval and marks map dirty (apex=%d, dirty=%s)",
            cellAfterPlace and cellAfterPlace.apex or -1,
            tostring(realm:isMapDirty())
        )
    )
    s.screenshot("block-placed")
    s.wait()

    -- Verify removing at a higher workApex (e.g. apex=6) does NOT delete a lower 2-tall block below it
    editor().workApex = 6
    s.aim(56, 200 - 6 * TILE_Z)
    s.wait(1)
    local higherRemove = editor():resolveTarget("remove")
    s.expect(#higherRemove.removeBoxes == 0, "remove at workApex=6 ignores blocks strictly below working height")
    s.tap(MOUSE_SECONDARY, 2)
    s.wait(1)
    s.expect(realm.mapData:getCell(4, 13).apex == 2, "right-clicking at workApex=6 leaves lower 2-tall block untouched")

    -- Toggle erase mode (X) at workApex=0: hover preview shows exact removal box BEFORE committing
    editor().workApex = 0
    s.tap("x")
    s.aim(56, 200)
    s.wait(2)
    local removePreview = editor():resolveTarget("remove")
    s.expect(
        editor().eraseMode
            and #removePreview.removeBoxes == 1
            and removePreview.removeBoxes[1].col == 4
            and removePreview.removeBoxes[1].row == 13
            and removePreview.removeBoxes[1].bottom == 0
            and removePreview.removeBoxes[1].top == 2,
        "erase mode previews exact [0, 2) removal volume on hover before clicking"
    )
    s.screenshot("remove-preview")
    s.wait()

    -- Left-click in erase mode removes the previewed block and clears deep-compare dirty state
    s.tap(MOUSE_PRIMARY, 2)
    s.wait(2)
    s.tap("x") -- exit erase mode
    local cellAfterRemove = realm.mapData:getCell(4, 13)
    s.expect(
        cellAfterRemove ~= nil and cellAfterRemove.apex == 0 and not realm:isMapDirty(),
        string.format(
            "removing the placed block clears dirty state (apex=%d, dirty=%s)",
            cellAfterRemove and cellAfterRemove.apex or -1,
            tostring(realm:isMapDirty())
        )
    )

    -- 4. Drag stroke across two cells coalesces into a single undo entry; undo/redo round-trips
    local undoBeforeDrag = #editor().undoStack
    s.aim(56, 200)
    s.press(MOUSE_PRIMARY)
    s.wait(2)
    s.aim(72, 200) -- cell (5, 13)
    s.wait(2)
    s.release(MOUSE_PRIMARY)
    s.wait(2)
    s.expect(
        realm.mapData:getCell(4, 13).apex == 2 and realm.mapData:getCell(5, 13).apex == 2,
        "drag stroke paints both cells (4, 13) and (5, 13)"
    )
    s.expect(
        #editor().undoStack == undoBeforeDrag + 1,
        string.format("drag stroke coalesces into one undo entry (%d -> %d)", undoBeforeDrag, #editor().undoStack)
    )

    s.tap("z")
    s.wait(2)
    s.expect(
        realm.mapData:getCell(4, 13).apex == 0 and realm.mapData:getCell(5, 13).apex == 0,
        "single undo reverts entire coalesced drag stroke"
    )

    s.tap("y")
    s.wait(2)
    s.expect(
        realm.mapData:getCell(4, 13).apex == 2 and realm.mapData:getCell(5, 13).apex == 2,
        "redo restores coalesced drag stroke"
    )

    s.tap("z")
    s.wait(2)

    -- 5. Placing a block on top of a standing actor lifts the actor onto the block
    placeAtHeight(player, 56, 200, 0)
    editor().camX, editor().camY = Lens.panTo(88, 176, realm.mapQuery)
    s.aim(56, 200)
    s.wait(1)
    s.tap(MOUSE_PRIMARY, 2)
    s.wait(2)
    s.expect(
        player.elevation == 16 and player.z == 0 and not player.isAirborne,
        string.format(
            "placing a block on a standing actor lifts it onto the block (elev=%.0f, z=%.1f)",
            player.elevation,
            player.z
        )
    )
    s.screenshot("actor-lifted")
    s.wait()

    -- 6. Removing the block under a standing actor starts its fall on resume
    s.aim(56, 200)
    s.tap(MOUSE_SECONDARY, 2)
    s.wait(2)
    s.expect(
        player.elevation == 0 and player.z == 16 and player.isAirborne,
        string.format(
            "removing block under actor drops elevation and keeps worldZ for falling (elev=%.0f, z=%.1f)",
            player.elevation,
            player.z
        )
    )

    -- Exit editor -> live PlayState resumes and actor falls smoothly to ground
    s.tap(KEY_EDITOR)
    s.wait(4)
    s.screenshot("actor-falling")
    s.wait()
    local landed = s.waitUntil(function()
        return player.z == 0 and not player.isAirborne
    end, 60)
    s.expect(landed and player.elevation == 0, "actor falls and lands cleanly after exiting editor")

    -- 7. Sticker tool and Husk/Soul spawn tools with real sorted ghosts & authored spawn separation
    s.tap(KEY_EDITOR)
    s.wait(2)
    editor().camX, editor().camY = Lens.panTo(128, 128, realm.mapQuery)
    s.wait(1)

    -- Feet clear the step, but a full collider rebuild here used to lift the player.
    placeAtHeight(player, 232, 178, 0)
    local collider = realm.blockColliders[1]
    local stickerCountBefore = #realm.mapData.stickers
    s.tap("2")
    s.aim(56, 176)
    s.wait(1)
    s.tap(MOUSE_PRIMARY, 2)
    s.wait(2)
    s.expect(#realm.mapData.stickers == stickerCountBefore + 1, "sticker tool adds a sticker record")
    s.tap("z")
    s.wait(1)
    s.expect(#realm.mapData.stickers == stickerCountBefore, "undo removes placed sticker")

    s.expect(
        realm.blockColliders[1] == collider and not player.isAirborne and player.z == 0 and player.elevation == 0,
        "sticker edit and undo preserve physics beside a step"
    )

    -- Husk tool: verify real sorted ghost on plateau (workApex = 4) and commit
    s.aim(120, 72)
    s.tap("p") -- pick apex 4
    s.tap("3") -- husk tool
    s.aim(144, 108 - 32)
    s.wait(2)
    local ghost = realm.editorGhost
    s.expect(
        ghost ~= nil and ghost.elevation == 32 and ghost.collider == nil,
        string.format(
            "husk tool renders a real inert sorted ghost at workApex=4 (elev=%s, inert=%s)",
            ghost and tostring(ghost.elevation) or "nil",
            tostring(ghost and ghost.collider == nil)
        )
    )
    s.screenshot("ghost-spawn")
    s.wait()

    local huskCountBefore = #realm.husks
    local huskSpawnCountBefore = #realm.mapData.spawns.husks
    s.tap(MOUSE_PRIMARY, 2)
    s.wait(2)
    s.expect(
        #realm.husks == huskCountBefore + 1 and #realm.mapData.spawns.husks == huskSpawnCountBefore + 1,
        "husk tool commits authored spawn record and spawns live Husk"
    )

    -- Soul tool: moving a live Soul does not mutate its authored spawn record
    s.aim(56, 176)
    s.tap("p") -- pick apex 0
    s.tap("4") -- soul tool
    s.aim(64, 168)
    s.wait(2)
    s.tap(MOUSE_PRIMARY, 2)
    s.wait(2)
    local authoredSoul = realm.mapData.spawns.souls[#realm.mapData.spawns.souls]
    local liveSoul = realm.souls[#realm.souls]
    s.expect(authoredSoul ~= nil and liveSoul ~= nil, "soul tool commits authored record and live Soul")
    local authoredX, authoredY = authoredSoul.x, authoredSoul.y
    s.place(liveSoul, authoredX + 40, authoredY + 20)
    s.expect(
        authoredSoul.x == authoredX and authoredSoul.y == authoredY,
        "moving a live Soul never mutates its authored MapData spawn record"
    )

    -- 8. Realm:saveMap() writes maps/<name>.lua in dev mode, clears dirty flag, and reloads cleanly
    local tmpName = "_editor_scenario_tmp"
    local tmpAbsPath = love.filesystem.getSource() .. "/maps/" .. tmpName .. ".lua"
    local origName = realm.mapData.name
    s.expect(realm:isMapDirty(), "map is dirty before saving")
    realm.mapData.name = tmpName
    local savedOk, savedPath = realm:saveMap()
    local dirtyAfterSave = realm:isMapDirty()
    local reloaded = savedOk and MapData.load(tmpName) or nil
    -- Remove temp file immediately before assertions so a failure never leaves stray files in maps/.
    os.remove(tmpAbsPath)
    realm.mapData.name = origName

    s.expect(savedOk, "Realm:saveMap writes map file in dev mode (" .. tostring(savedPath) .. ")")
    s.expect(not dirtyAfterSave, "Realm:saveMap clears dirty flag")
    local sameOcc, reason = false, "reload failed"
    if reloaded then
        sameOcc, reason = realm.mapData:hasSameOccupancy(reloaded)
    end
    s.expect(sameOcc, "saved map reloads with identical block occupancy: " .. tostring(reason))
    s.expect(
        reloaded ~= nil and #reloaded.spawns.souls == #realm.mapData.spawns.souls,
        "saved map preserves authored soul spawns"
    )

    -- Exit EditorState cleanly and confirm ghosts are cleaned up
    s.tap(KEY_EDITOR)
    s.wait(2)
    s.expect(not GStateStack:isTop(EditorState.STATE_NAME), "Tab exits EditorState back to PlayState")
    s.expect(realm.editorGhost == nil, "exiting EditorState clears preview ghost")
end
