---Y-sorting checks: walking behind vs. in front of a tall off-grid Husk, solid base blocking,
---and deterministic exact-Y tie-breaking held across frames.
---@param s scenario
return function(s)
    local realm = s.realm()
    local player = s.player()

    local function drawIndexOf(vessel)
        local entries = realm.depthSort:getEntries()
        for i = 1, #entries do
            if entries[i] == vessel then
                return i
            end
        end
        return nil
    end

    local anchorX = player.x + 2.5
    local anchorY = player.y
    local plant = s.spawnHusk("pointPottedPlant", { x = anchorX, y = anchorY })
    s.expect(plant:getSortY() == anchorY, string.format("potted plant sorts at its ground anchor (%.1f)", plant:getSortY()))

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
    s.expect(
        drawIndexOf(plant) < drawIndexOf(player),
        "player south of pot draws in front of the plant"
    )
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
    s.expect(
        drawIndexOf(player) < drawIndexOf(plant),
        "player north of pot draws behind the plant"
    )
    s.screenshot("north-behind")
    s.wait()

    -- 3. Exact-Y overlap held across multiple frames keeps deterministic drawId order
    local plantB = s.spawnHusk("pointPottedPlant", { x = anchorX + 8, y = anchorY })
    s.place(player, anchorX - 24, anchorY)
    s.wait()
    s.expect(
        plant:getSortY() == plantB:getSortY(),
        string.format("exact-Y overlap matches sort baselines (%.1f == %.1f)", plant:getSortY(), plantB:getSortY())
    )

    local expectedFirst = plant.drawId < plantB.drawId
    local stableOrder = true
    for _ = 1, 10 do
        s.wait()
        local firstIdx = drawIndexOf(plant)
        local secondIdx = drawIndexOf(plantB)
        if (firstIdx < secondIdx) ~= expectedFirst then
            stableOrder = false
            break
        end
    end
    s.expect(stableOrder, "exact-Y overlap keeps deterministic drawId order across 10 frames")
    s.screenshot("exact-y-tie")
    s.wait()
end
