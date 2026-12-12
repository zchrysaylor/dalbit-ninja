---Custom tilemap checks:
---plateau occlusion from all 4 sides, elevated actor + shadow sorting on a plateau,
---culling/batching draw-order parity, and deterministic load -> pack -> reload round-trip.
---@param s scenario
return function(s)
    local realm = s.realm()
    local player = s.player()

    realm:loadMap("test-plateau")
    s.wait(2)

    local mapData = realm.mapData
    local mapQuery = realm.mapQuery
    local compiled = realm.compiledMap
    local renderer = realm.tileRenderer

    s.expect(
        mapData ~= nil and compiled ~= nil and mapQuery ~= nil,
        "custom map loads and compiles through MapData/MapCompiler/MapQuery"
    )
    s.expect(#compiled.clusters >= 7, string.format("compiled expected block clusters (%d)", #compiled.clusters))
    s.expect(#realm.blockColliders >= 7, string.format("created z-ranged block colliders (%d)", #realm.blockColliders))

    -- Identify the main plateau cluster at cell (7, 7), apex = 4.
    local plateauApex, plateauClusterId = mapQuery:surfaceAt(7, 7, 4)
    s.expect(
        plateauApex == 4 and plateauClusterId ~= nil,
        string.format("surfaceAt resolves main plateau (apex=%d, cluster=%s)", plateauApex, tostring(plateauClusterId))
    )

    -- Helper: find index of a specific dynamic entry (vessel body or shadow) in mergedPool.
    local function findMergedIndex(kind, vessel)
        local entries, count = renderer:getMergedEntries()
        for i = 1, count do
            local e = entries[i]
            if e.kind == kind and e.vessel == vessel then
                return i
            end
        end
        return nil
    end

    -- Helper: return min and max mergedPool indexes for tiles belonging to `clusterId`
    -- (optionally filtered to a specific column `col`).
    local function clusterTileIndexRange(clusterId, col)
        local entries, count = renderer:getMergedEntries()
        local firstIdx, lastIdx = nil, nil
        for i = 1, count do
            local e = entries[i]
            if e.kind == "tile" and e.clusterId == clusterId then
                if not col or (e.columnRun and e.columnRun.col == col) then
                    if not firstIdx then
                        firstIdx = i
                    end
                    lastIdx = i
                end
            end
        end
        return firstIdx, lastIdx
    end

    -- 1. Overview shots: plateau + stacked terrace + pillar + 1-row ledge (left),
    --    floating stone + stairs + overhanging 3-row stone-on-clay block (right)
    s.place(player, 128, 168)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    s.screenshot("overview")
    s.wait()

    s.place(player, 290, 96)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    s.screenshot("edge-cases")
    s.wait()

    -- Verify overhanging stone (rows 4..6, z=3..5) over clay base (rows 4..5, z=0..3) still emits
    -- the clay base's south wall at row 5 underneath the overhang.
    local _, clayBaseClusterId = mapQuery:surfaceAt(21, 5, 3)
    local clayBaseWallCount = 0
    for i = 1, #compiled.elevatedTiles do
        local t = compiled.elevatedTiles[i]
        if t.clusterId == clayBaseClusterId and t.layer == "side" then
            clayBaseWallCount = clayBaseWallCount + 1
        end
    end
    s.expect(
        clayBaseClusterId ~= nil and clayBaseWallCount > 0,
        string.format(
            "lower clay block under overhanging stone still emits its south wall (%d wall tiles)",
            clayBaseWallCount
        )
    )

    -- 2. North of main plateau (cols 6..11 -> x=80..176, rows 5..8 -> y=64..128): hidden behind plateau
    s.place(player, 104, 58)
    player.elevation = 0
    realm:refreshVesselSupport(player)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    local playerNorthIdx = findMergedIndex("vessel", player)
    local plateauCol7First = clusterTileIndexRange(plateauClusterId, 7)
    s.expect(
        playerNorthIdx ~= nil and plateauCol7First ~= nil and playerNorthIdx < plateauCol7First,
        string.format(
            "ground actor north of plateau draws behind it (player=%s < tile=%s)",
            tostring(playerNorthIdx),
            tostring(plateauCol7First)
        )
    )
    s.screenshot("north-behind")
    s.wait()

    -- 3. West of main plateau: overlapping west edge draws behind col 6; clear of edge does not
    s.place(player, 74, 96)
    player.elevation = 0
    realm:refreshVesselSupport(player)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    local playerWestOverlapIdx = findMergedIndex("vessel", player)
    local plateauCol6First = clusterTileIndexRange(plateauClusterId, 6)
    s.expect(
        playerWestOverlapIdx ~= nil and plateauCol6First ~= nil and playerWestOverlapIdx < plateauCol6First,
        string.format(
            "ground actor overlapping west plateau edge draws behind col 6 (player=%s < first=%s)",
            tostring(playerWestOverlapIdx),
            tostring(plateauCol6First)
        )
    )
    s.screenshot("west-beside")
    s.wait()

    -- Step slightly west so sprite no longer overlaps col 6 (x=66 -> sprite right = 74 < 80)
    s.place(player, 66, 96)
    s.wait(2)
    local playerWestClearIdx = findMergedIndex("vessel", player)
    s.expect(
        playerWestClearIdx ~= nil and plateauCol6First ~= nil and playerWestClearIdx > plateauCol6First,
        string.format(
            "ground actor clear of west edge is not forced behind col 6 (player=%s > first=%s)",
            tostring(playerWestClearIdx),
            tostring(plateauCol6First)
        )
    )

    -- 4. East of main plateau (east edge x=176): overlapping east edge draws behind col 11
    s.place(player, 182, 96)
    player.elevation = 0
    realm:refreshVesselSupport(player)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    local playerEastIdx = findMergedIndex("vessel", player)
    local plateauCol11First = clusterTileIndexRange(plateauClusterId, 11)
    s.expect(
        playerEastIdx ~= nil and plateauCol11First ~= nil and playerEastIdx < plateauCol11First,
        string.format(
            "ground actor overlapping east plateau edge draws behind col 11 (player=%s < first=%s)",
            tostring(playerEastIdx),
            tostring(plateauCol11First)
        )
    )
    s.screenshot("east-beside")
    s.wait()

    -- 5. South of main plateau (south edge y=128): draws in front of plateau wall
    s.place(player, 104, 134)
    player.elevation = 0
    realm:refreshVesselSupport(player)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    local playerSouthIdx = findMergedIndex("vessel", player)
    local _, plateauLastIdx = clusterTileIndexRange(plateauClusterId)
    s.expect(
        playerSouthIdx ~= nil and plateauLastIdx ~= nil and playerSouthIdx > plateauLastIdx,
        string.format(
            "ground actor south of plateau draws in front of cliff wall (player=%s > last=%s)",
            tostring(playerSouthIdx),
            tostring(plateauLastIdx)
        )
    )
    s.screenshot("south-in-front")
    s.wait()

    -- 6. Elevated actor standing ON main plateau: support bump puts both shadow and body above plateau tiles,
    --    and two Vessels on the plateau sort against each other by depthSortY (chest at y=112 vs player at y=106).
    s.place(player, 132, 106)
    player.elevation = 4 * TILE_Z
    Height.wake(player)
    realm:refreshVesselSupport(player)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    local playerOnIdx = findMergedIndex("vessel", player)
    local shadowOnIdx = findMergedIndex("shadow", player)
    local chestOnIdx = findMergedIndex("vessel", realm.husks[1])
    local _, plateauAllLast = clusterTileIndexRange(plateauClusterId)
    local _, stackedClusterId = mapQuery:surfaceAt(8, 5, 6)
    local _, stackedAllLast = clusterTileIndexRange(stackedClusterId)
    s.expect(
        player.supportId == plateauClusterId,
        string.format(
            "actor on plateau binds supportId (%s == %s)",
            tostring(player.supportId),
            tostring(plateauClusterId)
        )
    )
    s.expect(
        shadowOnIdx ~= nil
            and playerOnIdx ~= nil
            and plateauAllLast ~= nil
            and shadowOnIdx > plateauAllLast
            and playerOnIdx > shadowOnIdx,
        string.format(
            "elevated actor and shadow draw over plateau cap (plateauLast=%s < shadow=%s < body=%s)",
            tostring(plateauAllLast),
            tostring(shadowOnIdx),
            tostring(playerOnIdx)
        )
    )
    s.expect(
        stackedAllLast ~= nil and playerOnIdx ~= nil and playerOnIdx > stackedAllLast,
        string.format(
            "actor on plateau south of stacked terrace draws in front of stacked cliff (stackedLast=%s < player=%s)",
            tostring(stackedAllLast),
            tostring(playerOnIdx)
        )
    )
    s.expect(
        chestOnIdx ~= nil and playerOnIdx ~= nil and playerOnIdx < chestOnIdx,
        string.format(
            "two actors on same plateau sort by depthSortY (player=%s < chest=%s)",
            tostring(playerOnIdx),
            tostring(chestOnIdx)
        )
    )
    s.screenshot("on-plateau")
    s.wait()

    -- Also capture debug sort inspector view once
    Debug.showColliders = true
    s.wait(2)
    s.screenshot("debug-inspector")
    s.wait()
    Debug.showColliders = false
    s.wait(1)

    -- 7. Real pixel-exact parity check: render the current frame into offscreen canvases under
    --    (culling=true, batching=true), (culling=true, batching=false), and (culling=false, batching=false)
    --    and verify every rendered RGBA pixel matches identically.
    local function renderPixels(culling, batching)
        renderer:setCullingEnabled(culling)
        renderer:setBatchingEnabled(batching)
        local canvas = love.graphics.newCanvas(View.getWidth(), View.getHeight())
        local prevCanvas = love.graphics.getCanvas()
        love.graphics.setCanvas(canvas)
        realm:draw()
        love.graphics.setCanvas(prevCanvas)
        local pixels = canvas:newImageData():getString()
        canvas:release()
        return pixels
    end

    -- Frame a scene with dynamic actors interleaved among multiple tilesets and off-screen tiles.
    s.place(player, 104, 134)
    player.elevation = 0
    realm:refreshVesselSupport(player)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(1)

    local pixelsCulledBatched = renderPixels(true, true)
    local batchedRuns = renderer:getLastBatchRunCount()
    local visibleEntries, visibleCount = renderer:getVisibleEntries()
    local visibleTileCount = 0
    for i = 1, visibleCount do
        if visibleEntries[i].kind == "tile" then
            visibleTileCount = visibleTileCount + 1
        end
    end
    local pixelsCulledUnbatched = renderPixels(true, false)
    local pixelsUnculledUnbatched = renderPixels(false, false)

    renderer:setCullingEnabled(true)
    renderer:setBatchingEnabled(true)

    s.expect(
        batchedRuns > 0 and batchedRuns < visibleTileCount,
        string.format(
            "SpriteBatch setDrawRange collapses tiles into runs (%d runs for %d visible tiles)",
            batchedRuns,
            visibleTileCount
        )
    )
    s.expect(
        pixelsCulledBatched == pixelsCulledUnbatched,
        "rendered pixels are byte-identical with setDrawRange batching enabled vs disabled"
    )
    s.expect(
        pixelsCulledBatched == pixelsUnculledUnbatched,
        "rendered pixels are byte-identical with culling+batching enabled vs both disabled"
    )

    -- 8. Load -> pack -> serialize -> reload produces identical occupancy & deterministic output
    local serialized1 = mapData:serialize()
    local loader, loadErr = loadstring(serialized1)
    s.expect(loader ~= nil, "serialized map is valid Lua: " .. tostring(loadErr))
    local reloadedRaw = loader()
    local reloadedData = MapData.new(reloadedRaw, "test-plateau-reloaded")
    local sameOccupancy, occReason = mapData:hasSameOccupancy(reloadedData)
    s.expect(sameOccupancy, "load -> pack -> reload preserves identical occupancy: " .. tostring(occReason))
    s.expect(reloadedData:serialize() == serialized1, "serialization is deterministic across reload")

    -- A long, taller neighbor used to pull the player behind their own floor.
    realm:replaceMapData(MapData.new({
        version = 1,
        width = 40,
        height = 18,
        blocks = {
            { type = "clay", x = 5, y = 3, xSpan = 4, ySpan = 8, zSpan = 1 },
            { type = "stone", x = 9, y = 3, xSpan = 4, ySpan = 8, zSpan = 4 },
        },
        stickers = { { sprite = "flowers", x = 120, y = 120, apex = 1 } },
        spawns = { husks = { { id = "pointChest", x = 600, y = 112 } } },
    }))
    s.place(player, 122, 120)
    player.elevation = 8
    Height.updateFooting(player, realm.mapQuery)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(3)
    local floor, decal, cliff
    local entries = renderer:getMergedEntries()
    for i, e in ipairs(entries) do
        if e.tileId == "flowers" then
            decal = i
        elseif e.x == 112 and e.y == 104 then
            floor = i
        end
        if e.x == 128 and e.y == 96 then
            cliff = i
        end
    end
    local body = findMergedIndex("vessel", player)
    local shadow = findMergedIndex("shadow", player)
    s.expect(
        floor and shadow and body and cliff and floor < shadow and shadow < body and body < cliff,
        "player and shadow stay above their own floor and behind the overlapping stone"
    )
    s.expect(decal and floor < decal and decal < shadow, "stickers stay on the floor under the shadow")
    s.screenshot("adjacent-cliffs")
    s.wait()
    local culled = renderPixels(true, true)
    s.expect(not findMergedIndex("vessel", realm.husks[1]), "offscreen chest skipped before sorting")
    local full = renderPixels(false, true)
    s.expect(
        findMergedIndex("vessel", realm.husks[1]) ~= nil and full == culled,
        "offscreen actor culling preserves every pixel"
    )
    renderer:setCullingEnabled(true)
end
