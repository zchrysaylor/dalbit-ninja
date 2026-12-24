---Platforms, navigation, pairwise occlusion, and overhang drop-shadow verification scenario:
---Tests surface-only wooden bridge decks (actor underneath + actor on deck simultaneously, ceiling clamp,
---seamless cliff-to-bridge crossing & shadows), GPU overhang drop-shadow projection onto lower surfaces
---with zero leak underneath the bridge, lazy NavGraph building + NPC chasing up 8px stairs and across a
---bridge then returning home down the stairs, unreachable-cliff give-up, routing
---around a breakable crate, stuck recovery, and pairwise occlusion `coverTile` veto.

local function findEntryIndex(entries, count, pred)
    for i = 1, count do
        if pred(entries[i]) then
            return i
        end
    end
    return nil
end

local function buildNavigationMapDef()
    return {
        version = 1,
        width = 24,
        height = 16,
        tileWidth = 16,
        tileHeight = 16,
        defaultSpawn = { x = 136, y = 160, apex = 0 },
        groundBlock = "sod",
        blocks = {
            -- Left plateau: cols 3..7 (x=32..112), rows 4..8 (y=48..128), apex=4 (32px)
            { x = 3, y = 4, xSpan = 5, ySpan = 5, zSpan = 4, type = "sod" },
            -- Connected 8px half-step stairs ascending north onto left plateau: cols 6..7, rows 11..9
            { x = 6, y = 9, xSpan = 2, ySpan = 1, zSpan = 3, type = "clay" },
            { x = 6, y = 10, xSpan = 2, ySpan = 1, zSpan = 2, type = "clay" },
            { x = 6, y = 11, xSpan = 2, ySpan = 1, zSpan = 1, type = "clay" },

            -- Right plateau: cols 11..15 (x=160..240), rows 4..8 (y=48..128), apex=4 (32px)
            -- Separated from left plateau by a 3-tile canyon (cols 8..10 -> x=112..160)
            { x = 11, y = 4, xSpan = 5, ySpan = 5, zSpan = 4, type = "sod" },

            -- Isolated unreachable stone plateau: cols 18..20, rows 4..6, apex=4 (32px)
            { x = 18, y = 4, xSpan = 3, ySpan = 3, zSpan = 4, type = "stone" },
        },
        terrain = {
            -- Dirt path running through the canyon underneath the bridge
            { vx = 9, vy = 4, vxSpan = 2, vySpan = 9, type = "dirt" },
        },
        layers = {
            ground = {},
            overhead = {},
        },
        stickers = {
            { sprite = "flowers", x = 56, y = 84, apex = 4 },
            { sprite = "tuft2", x = 200, y = 76, apex = 4 },
        },
        spawns = {
            husks = {
                -- Horizontal wooden bridge spanning cols 8..10 (x=112..160), rows 6..7 (y=80..112) at apex=4
                { id = "pointWoodBridgeH", x = 136, y = 112, apex = 4 },
                -- Vertical wooden bridge extending south from right plateau: cols 12..13, rows 9..11 at apex=4
                { id = "pointWoodBridgeV", x = 192, y = 176, apex = 4 },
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

    local mapData = MapData.new(buildNavigationMapDef(), "navigation-test")
    realm:replaceMapData(mapData, { markClean = true })
    s.wait(2)

    -- 1. Verify lazy NavGraph (not built until first AI query) and registered bridge platforms
    s.expect(
        realm.navGraph.dirty == true and realm.navGraph.buildCount == 0,
        string.format(
            "NavGraph stays lazy after rebuildMap (dirty=%s, builds=%d)",
            tostring(realm.navGraph.dirty),
            realm.navGraph.buildCount
        )
    )
    local platforms = realm.mapQuery:getPlatforms()
    s.expect(#platforms == 2, string.format("registered 2 bridge platform decks (got %d)", #platforms))

    local hBridge = nil
    for i = 1, #realm.husks do
        if realm.husks[i].platform and realm.husks[i].platform.width == 48 then
            hBridge = realm.husks[i]
            break
        end
    end
    s.expect(hBridge ~= nil, "horizontal wooden bridge Husk spawned")

    -- 2. Simultaneous actor UNDER bridge (elev=0) and actor ON bridge deck (elev=32)
    -- First verify at identical ground (136, 96) that surfaceOnly never pulls the under-bridge actor up.
    local underNpc = s.spawn("pointNinjaMageBlack", { x = 136, y = 96, ai = false })
    s.place(underNpc, 136, 96, 0)
    s.place(player, 136, 96, 32)
    Lens.panTo(136, 96, mapData)
    s.wait(3)

    s.expect(
        underNpc.elevation == 0 and underNpc.supportPlatform == nil,
        string.format("actor underneath surfaceOnly bridge stays on ground (elev=%.0f)", underNpc.elevation)
    )
    s.expect(
        player.elevation == 32 and player.supportPlatform ~= nil,
        string.format("actor on bridge deck stays supported at elev=32 (elev=%.0f)", player.elevation)
    )

    -- Move underNpc to (136, 82, elev=0) so its sprite visually tucks right underneath the bridge deck at y=48..80
    s.place(underNpc, 136, 82, 0)
    s.wait(2)

    local entries, count = realm.tileRenderer:getMergedEntries()
    local underIdx = findEntryIndex(entries, count, function(e)
        return e.kind == "vessel" and e.vessel == underNpc
    end)
    local bridgeIdx = findEntryIndex(entries, count, function(e)
        return e.kind == "vessel" and e.vessel == hBridge
    end)
    local playerShadowIdx = findEntryIndex(entries, count, function(e)
        return e.kind == "shadow" and e.vessel == player
    end)
    local playerIdx = findEntryIndex(entries, count, function(e)
        return e.kind == "vessel" and e.vessel == player
    end)
    s.expect(
        underIdx
            and bridgeIdx
            and playerShadowIdx
            and playerIdx
            and underIdx < bridgeIdx
            and bridgeIdx < playerShadowIdx
            and playerShadowIdx < playerIdx,
        string.format(
            "bridge draw order: under(%s) < bridge(%s) < shadow(%s) < onDeck(%s)",
            tostring(underIdx),
            tostring(bridgeIdx),
            tostring(playerShadowIdx),
            tostring(playerIdx)
        )
    )
    s.screenshot("bridge-over-and-under")

    underNpc:markForRemoval()
    s.wait(2)

    -- 3. Thin-surface ceiling clamp: jumping underneath the bridge clamps against underside (32 - 4 - player.zHeight)
    local expectedClampZ = 32 - 4 - (player.zHeight or player.height or 16)
    s.place(player, 136, 96, 0)
    Lens.panTo(136, 96, mapData)
    s.wait(2)
    s.tap(KEY_JUMP)
    local peakZ = 0
    local stayedUnder = true
    for _ = 1, 40 do
        s.wait()
        if player.z > peakZ then
            peakZ = player.z
        end
        if player.elevation ~= 0 then
            stayedUnder = false
        end
    end
    s.expect(
        stayedUnder and peakZ > 4 and peakZ <= expectedClampZ + 0.5,
        string.format(
            "jump under bridge clamps against underside (peakZ=%.2f <= %.1f, stayedUnder=%s)",
            peakZ,
            expectedClampZ,
            tostring(stayedUnder)
        )
    )

    -- 4. Walk seamlessly from left plateau across horizontal bridge onto right plateau at constant elev=32
    s.place(player, 100, 96, 32)
    Lens.panTo(136, 80, mapData)
    s.wait(2)
    local droppedDuringCrossing = false
    local crossedBridge = false
    s.press(KEY_RIGHT)
    for _ = 1, 90 do
        s.wait()
        if player.elevation ~= 32 then
            droppedDuringCrossing = true
        end
        if player.x >= 172 then
            crossedBridge = true
            break
        end
    end
    s.release(KEY_RIGHT)
    s.expect(
        crossedBridge and not droppedDuringCrossing,
        string.format(
            "walked seamlessly plateau -> bridge -> plateau at elev=32 (x=%.1f, dropped=%s)",
            player.x,
            tostring(droppedDuringCrossing)
        )
    )

    -- 5. Overhang drop-shadow projection pixel verification at the south edge of the horizontal bridge
    -- Bridge south edge is y=112 (elev=32 -> visual Y=80). Ground directly below is y=112..118 (visual Y=112..118).
    -- Player at (136, 110, elev=32): shadow center ground=(136, 113) -> hangs off south edge of bridge onto ground!
    s.place(player, 32, 224, 0)
    s.wait(2)
    Lens.panTo(136, 96, mapData)
    local baselineImg = s.captureRealm()

    s.place(player, 136, 110, 32)
    s.wait(2)
    Lens.panTo(136, 96, mapData)
    s.screenshot("bridge-overhang-shadow")
    local maskedImg = s.captureRealm()

    -- (a) Primary shadow on bridge deck at (136, 110 - 32 = 78)
    local deckSx, deckSy = s.worldToPixel(136, 78)
    -- (b) Projected drop shadow on ground south of bridge at (136, 114)
    local groundProjSx, groundProjSy = s.worldToPixel(136, 114)
    -- (c) Ground underneath the solid bridge deck at (136, 110) -> casterPos (136, 78) is ON deck, so must NOT leak!
    local underLeakSx, underLeakSy = s.worldToPixel(136, 110)

    local function pixelDiff(imgA, imgB, sx, sy)
        local r1, g1, b1 = imgA:getPixel(sx, sy)
        local r2, g2, b2 = imgB:getPixel(sx, sy)
        return math.abs(r1 - r2) + math.abs(g1 - g2) + math.abs(b1 - b2)
    end

    local deckDiff = pixelDiff(baselineImg, maskedImg, deckSx, deckSy)
    local projDiff = pixelDiff(baselineImg, maskedImg, groundProjSx, groundProjSy)
    local leakDiff = pixelDiff(baselineImg, maskedImg, underLeakSx, underLeakSy)

    s.expect(deckDiff > 0.02, string.format("primary shadow visible on bridge deck (diff=%.3f)", deckDiff))
    s.expect(
        projDiff > 0.015,
        string.format("overhang drop-shadow projects onto lower ground below bridge edge (diff=%.3f)", projDiff)
    )
    s.expect(
        leakDiff < 0.004,
        string.format("projected shadow does not leak underneath solid bridge deck (diff=%.4f)", leakDiff)
    )

    baselineImg:release()
    maskedImg:release()

    -- 6. NavGraph lazy build + SHIPPED unmodified pointCamoRed chasing up 8px stairs & across bridge
    -- Chaser on ground at (120, 148, elev=0) right beside the clay stairs (cols 6..7, rows 9..11);
    -- player on left plateau at (104, 120, elev=32) -> distance 32.2px <= shipped detectionRadius (40).
    local chaser = s.spawn("pointCamoRed", { x = 120, y = 148, ai = true })
    s.place(chaser, 120, 148, 0)
    s.place(player, 104, 120, 32)
    Lens.panTo(136, 112, mapData)
    s.wait(2)

    -- Verify pathfinding is throttled by NAV_REPATH_INTERVAL (not 60 A* searches in 60 frames).
    local searchesBeforeThrottle = realm.navGraph.searchCount
    for _ = 1, 60 do
        s.wait()
    end
    local searchesIn60Frames = realm.navGraph.searchCount - searchesBeforeThrottle
    s.expect(
        searchesIn60Frames <= 15,
        string.format(
            "NavGraph reachability cache throttles searches (%d searches in 60 frames <= 15)",
            searchesIn60Frames
        )
    )

    local climbedOntoPlateau = s.waitUntil(function()
        return chaser.elevation == 32 and chaser.y <= 128
    end, 180)
    s.expect(
        realm.navGraph.buildCount == 1,
        string.format("NavGraph built lazily exactly once on AI query (builds=%d)", realm.navGraph.buildCount)
    )
    s.expect(
        climbedOntoPlateau,
        string.format(
            "shipped pointCamoRed routed around cliff and climbed 8px stairs onto plateau (x=%.1f, y=%.1f, elev=%.0f)",
            chaser.x,
            chaser.y,
            chaser.elevation
        )
    )

    -- Lead the shipped chaser east across the wooden bridge onto the right plateau (staying within 40px aggro).
    s.place(player, 118, 96, 32)
    s.waitUntil(function()
        return chaser.x >= 104 and chaser.y <= 106
    end, 90)
    s.place(player, 144, 96, 32)
    s.waitUntil(function()
        return chaser.x >= 132
    end, 90)
    s.place(player, 174, 96, 32)
    local crossedOntoRightPlateau = s.waitUntil(function()
        return chaser.elevation == 32 and chaser.x >= 162
    end, 120)
    s.expect(
        crossedOntoRightPlateau,
        string.format(
            "shipped pointCamoRed chased player across wooden bridge onto right plateau (x=%.1f, y=%.1f, elev=%.0f)",
            chaser.x,
            chaser.y,
            chaser.elevation
        )
    )
    s.screenshot("npc-crossed-stairs-and-bridge")

    -- 6b. Plateau-gap drop-off safety: NPC on north side of left plateau chasing player on north side of right plateau
    --     (same elevation=32 across the canyon gap) must route via the bridge instead of walking off the cliff.
    local directAcrossGap = chaser:hasDirectGroundPathTo(184, 72, player.collider.body, 32)
    s.place(chaser, 100, 72, 32)
    s.place(player, 168, 72, 32)
    local gapBlocked = not chaser:hasDirectGroundPathTo(player.x, player.y, player.collider.body, player.elevation)
    s.expect(
        gapBlocked,
        string.format(
            "NavGraph walkable-line check detects canyon drop-off between same-height plateaus (blocked=%s, prev=%s)",
            tostring(gapBlocked),
            tostring(directAcrossGap)
        )
    )
    local stayedElevatedAcrossGap = true
    local reachedAcrossViaBridge = false
    for _ = 1, 210 do
        s.wait()
        if chaser.elevation < 32 then
            stayedElevatedAcrossGap = false
        end
        if chaser.x >= 158 and chaser.elevation == 32 then
            reachedAcrossViaBridge = true
            break
        end
    end
    s.expect(
        stayedElevatedAcrossGap and reachedAcrossViaBridge,
        string.format(
            "chaser detours across bridge instead of walking off canyon cliff (x=%.1f, elev=%.0f, stayedHigh=%s)",
            chaser.x,
            chaser.elevation,
            tostring(stayedElevatedAcrossGap)
        )
    )

    -- 7. Unreachable isolated stone plateau: NavGraph returns nil and NPC returns home down the stairs
    local isolatedPath = realm.navGraph:findPath(chaser.x, chaser.y, chaser.elevation, 296, 80, 32)
    s.expect(isolatedPath == nil, "NavGraph reports isolated stone plateau as unreachable")

    s.place(player, 296, 80, 32)
    Lens.panTo(136, 128, mapData)
    local returnedHome = s.waitUntil(function()
        return chaser.elevation == 0 and chaser.stateMachine.currentState.stateName == NpcWanderState.STATE_NAME
    end, 420)
    s.expect(
        returnedHome,
        string.format(
            "NPC gave up on unreachable plateau and navigated back down stairs to ground home (elev=%.0f, state=%s)",
            chaser.elevation,
            chaser.stateMachine.currentState.stateName
        )
    )
    chaser:markForRemoval()
    s.wait(2)

    -- 7b. One-way ledge drop: an NPC whose home is on an unreachable plateau adopts its ground spot instead of getting stuck
    local stranded = s.spawn("pointCamoRed", { x = 296, y = 80, ai = true })
    stranded.ai.homeX = 296
    stranded.ai.homeY = 80
    stranded.ai.homeElevation = 32
    s.place(stranded, 296, 120, 0)
    s.place(player, 32, 224, 0)
    stranded:changeState(NpcReturnState.STATE_NAME)
    local settledAtNewHome = s.waitUntil(function()
        return stranded.stateMachine.currentState.stateName == NpcWanderState.STATE_NAME
            and stranded.ai.homeElevation == 0
    end, 30)
    s.expect(
        settledAtNewHome,
        string.format(
            "stranded NPC adopts ground home instead of getting stuck in returnHome (homeElev=%.0f, state=%s)",
            stranded.ai.homeElevation or -1,
            stranded.stateMachine.currentState.stateName
        )
    )
    stranded:markForRemoval()
    s.wait(2)

    -- 7c. Runtime obstacles: a crate that spawns mid-game closes the direct line without a graph rebuild,
    -- the chaser walks around it, and breaking it reopens the line.
    local builds = realm.navGraph.buildCount
    local crate = s.spawnHusk("pointChest", { x = 200, y = 221 })
    crate.collider.body:setType("dynamic")
    crate.collider.body:setMass(10000)
    local crateChaser = s.spawn("pointCamoRed", { x = 180, y = 216, ai = true })
    s.place(crateChaser, 180, 216, 0)
    s.place(player, 218, 216, 0)
    Lens.panTo(200, 216, mapData)
    s.wait(1)
    local function hasDirectPath()
        return crateChaser:hasDirectGroundPathTo(player.x, player.y, player.collider.body, 0)
    end
    s.expect(not hasDirectPath(), "crate closes the direct path")
    local roundedCrate = s.waitUntil(function()
        return crateChaser.x > 206
    end, 240)
    s.expect(
        roundedCrate,
        string.format("chaser walks around the crate (x=%.1f, y=%.1f)", crateChaser.x, crateChaser.y)
    )
    s.screenshot("npc-rounds-crate")

    s.place(crateChaser, 180, 216, 0)
    s.wait(1)
    s.expect(not hasDirectPath(), "crate still closes the direct path")
    crate:markForRemoval()
    s.wait(1)
    s.expect(hasDirectPath(), "breaking the crate reopens the direct path")
    s.expect(
        realm.navGraph.buildCount == builds,
        string.format("crate never rebuilt the NavGraph (builds=%d -> %d)", builds, realm.navGraph.buildCount)
    )

    -- 7d. Stuck recovery: another Soul is not a nav obstacle, so only pushing without progress gets around it.
    local blocker = s.spawn("pointNinjaMageBlack", { x = 200, y = 216, ai = false })
    s.place(blocker, 200, 216, 0)
    blocker.collider.body:setMass(10000)
    s.place(crateChaser, 180, 216, 0)
    s.expect(hasDirectPath(), "nav does not see the blocker")
    local sawJam = false
    local roundedJam = s.waitUntil(function()
        sawJam = sawJam or crateChaser:getBlockedNavNodes() ~= nil
        return crateChaser.x > 206
    end, 300)
    s.expect(
        sawJam and roundedJam,
        string.format(
            "stuck chaser replans around a jam (jam=%s, x=%.1f, y=%.1f)",
            tostring(sawJam),
            crateChaser.x,
            crateChaser.y
        )
    )
    blocker:markForRemoval()
    crateChaser:markForRemoval()
    s.wait(2)

    -- 8. Pairwise dynamic occlusion with `coverTile` veto beside west edge of left plateau (x=32, col 3)
    local behindCliffNpc = s.spawn("pointNinjaMageBlack", { x = 30, y = 96, ai = false })
    local clearNpc = s.spawn("pointNinjaMageBlack", { x = 22, y = 92, ai = false })
    s.place(behindCliffNpc, 30, 96, 0)
    s.place(clearNpc, 22, 92, 0)
    s.place(player, 22, 160, 0)
    Lens.panTo(48, 96, mapData)
    s.wait(3)

    local occEntries, occCount = realm.tileRenderer:getMergedEntries()
    local behindNpcIdx = findEntryIndex(occEntries, occCount, function(e)
        return e.kind == "vessel" and e.vessel == behindCliffNpc
    end)
    local col3FirstTileIdx = findEntryIndex(occEntries, occCount, function(e)
        return e.kind == "tile" and e.columnRun and e.columnRun.col == 3
    end)
    s.expect(
        behindNpcIdx and col3FirstTileIdx and behindNpcIdx < col3FirstTileIdx,
        string.format(
            "coverTile veto keeps cliff-occluded actor behind col 3 despite overlapping neighbor (npc=%s < tile=%s)",
            tostring(behindNpcIdx),
            tostring(col3FirstTileIdx)
        )
    )
    s.screenshot("pairwise-cover-veto")

    behindCliffNpc:markForRemoval()
    clearNpc:markForRemoval()
    s.wait(2)
end
