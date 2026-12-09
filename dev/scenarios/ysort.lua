---Y-sorting checks: walking behind vs. in front of a tall off-grid Husk, solid base blocking,
---and deterministic exact-Y tie-breaking held across frames (static overlap and moving player).
---@param s scenario
return function(s)
    local realm = s.realm()
    local player = s.player()

    -- non-integer X to verify off-grid Husk placement independent of the 16px tile grid
    local OFF_GRID_OFFSET_X = 2.5

    local function drawIndexOf(target)
        local entries, count = realm.tileRenderer:getMergedEntries()
        for i = 1, count do
            local entry = entries[i]
            if
                (entry.kind == "vessel" and entry.vessel == target)
                or (entry.kind == "overhang" and entry.overhang == target)
            then
                return i
            end
        end
        return nil
    end

    local function isDrawnBefore(first, second)
        local firstIdx = drawIndexOf(first)
        local secondIdx = drawIndexOf(second)
        return firstIdx ~= nil and secondIdx ~= nil and firstIdx < secondIdx
    end

    local anchorX = player.x + OFF_GRID_OFFSET_X
    local anchorY = player.y
    local plant = s.spawnHusk("pointPottedPlant", { x = anchorX, y = anchorY })
    s.expect(
        plant:getSortY() == anchorY,
        string.format("potted plant sorts at its ground anchor (%.1f)", plant:getSortY())
    )

    -- 1. Base blocks movement when walking north from directly south of the pot
    s.place(player, anchorX, anchorY + 22)
    s.wait()
    s.press(KEY_UP)
    s.wait(25)
    s.release(KEY_UP)
    s.wait(2)
    s.expect(
        player.y > anchorY and player.y < anchorY + 6,
        string.format("pot base blocks feet snugly in front (player.y=%.1f, anchorY=%.1f)", player.y, anchorY)
    )
    s.expect(isDrawnBefore(plant, player), "player south of pot draws in front of the plant")
    s.screenshot("south-in-front")
    s.wait()

    -- 2. Canopy does not block walking closely behind (north of) the pot, and player draws behind it
    local behindY = anchorY - 14
    s.place(player, anchorX - 24, behindY)
    s.wait()
    s.press(KEY_RIGHT)
    local reachedCenter = s.waitUntil(function()
        return player.x >= anchorX
    end, 40)
    s.release(KEY_RIGHT)
    s.wait(2)
    s.expect(reachedCenter, string.format("player walks freely behind the plant's leaves (player.x=%.1f)", player.x))
    s.expect(isDrawnBefore(player, plant), "player north of pot draws behind the plant")
    s.screenshot("north-behind")
    s.wait()

    -- 3. Exact-Y tie with a moving player stays deterministic across frames
    local playerTieY = anchorY - player.sortOffsetY
    s.place(player, anchorX - 28, playerTieY)
    s.wait()
    s.expect(
        player:getSortY() == plant:getSortY(),
        string.format("moving player tie matches sort baselines (%.1f == %.1f)", player:getSortY(), plant:getSortY())
    )

    -- On an exact-Y tie, TileRenderer breaks ties by typePriority (Husk < Vessel), so plant draws behind player.
    local stableMovingOrder = true
    s.press(KEY_LEFT)
    for _ = 1, 10 do
        s.wait()
        if player:getSortY() ~= plant:getSortY() or not isDrawnBefore(plant, player) then
            stableMovingOrder = false
            break
        end
    end
    s.release(KEY_LEFT)
    s.expect(
        stableMovingOrder,
        "moving player on exact-Y tie keeps deterministic Husk-before-Vessel order across 10 frames"
    )

    -- 4. Exact-Y visual overlap between two Husks stays deterministic across frames
    local plantB = s.spawnHusk("pointPottedPlant", { x = anchorX + 8, y = anchorY })
    s.place(player, anchorX - 24, anchorY)
    s.wait()
    s.expect(
        plant:getSortY() == plantB:getSortY(),
        string.format("exact-Y overlap matches sort baselines (%.1f == %.1f)", plant:getSortY(), plantB:getSortY())
    )

    local expectedFirst = plant.drawId < plantB.drawId
    local stableOverlapOrder = true
    for _ = 1, 10 do
        s.wait()
        if isDrawnBefore(plant, plantB) ~= expectedFirst then
            stableOverlapOrder = false
            break
        end
    end
    s.expect(stableOverlapOrder, "exact-Y overlap keeps deterministic drawId order across 10 frames")
    s.screenshot("exact-y-tie")
    s.wait()

    -- 5. Overhang sorting: player stepping into a doorway draws in front of the interior base
    --    and underneath the foreground arch overhang.
    local tentAnchorX = anchorX + 64
    local tentAnchorY = anchorY
    local tent = s.spawnHusk("pointTent", { x = tentAnchorX, y = tentAnchorY })
    s.expect(tent.overhang ~= nil, "tent spawns with a foreground overhang")

    s.place(player, tentAnchorX, tentAnchorY + 2)
    s.wait()
    s.expect(
        isDrawnBefore(tent, player) and isDrawnBefore(tent.overhang, player),
        "player outside tent doorway draws in front of both base and arch overhang"
    )

    s.place(player, tentAnchorX - 28, tentAnchorY - 3)
    s.wait()
    s.expect(
        isDrawnBefore(tent.overhang, player),
        "player beside tent corner with feet south of front edge draws in front of tent overhang"
    )

    s.place(player, tentAnchorX, tentAnchorY - 5)
    s.wait()
    s.expect(
        isDrawnBefore(tent, player) and isDrawnBefore(player, tent.overhang),
        "player stepping into tent doorway draws in front of interior base and under arch overhang"
    )
    s.screenshot("tent-under-arch")
    s.wait()

    -- Tent owns its front doorway post colliders, blocking entry through the front flaps
    s.place(player, tentAnchorX - 16, tentAnchorY + 12)
    s.wait()
    s.press(KEY_UP)
    s.wait(20)
    s.release(KEY_UP)
    s.wait(2)
    s.expect(
        player.y >= tentAnchorY - 1,
        string.format("tent front post collider blocks walking through the left flap (player.y=%.1f)", player.y)
    )
end
