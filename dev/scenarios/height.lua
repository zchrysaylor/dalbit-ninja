---Height movement and combat checks:
---cliff blocking, 8px half-step stair climbing, jumping onto a 16px ledge, walking off a plateau
---with smooth non-snapping fall, walking under a floating block, shuriken flying over low ground
---into a taller wall, melee/interact height separation, and NPC cliff chase give-up.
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

    -- 1. Walking into the 32px main plateau cliff (y=128) is blocked
    placeAtHeight(player, 104, 146, 0)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    s.press(KEY_UP)
    s.wait(30)
    s.release(KEY_UP)
    s.wait(2)
    s.expect(
        player.elevation == 0 and player.y >= 129,
        string.format("32px cliff blocks ground movement (y=%.1f, elev=%.0f)", player.y, player.elevation)
    )

    -- 2. Climbing the connected 8px clay stairs (cols 10..11 -> x=160, rows 11..9 -> y=176..128) onto main plateau (elev=32)
    placeAtHeight(player, 160, 184, 0)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    s.press(KEY_UP)
    local reachedPlateau = s.waitUntil(function()
        return player.elevation == 32 and player.y < 120
    end, 120)
    s.release(KEY_UP)
    s.wait(4)
    s.expect(
        reachedPlateau and player.supportId ~= nil,
        string.format(
            "walking up 8px half-step stairs climbs onto main plateau (y=%.1f, elev=%.0f, sup=%s)",
            player.y,
            player.elevation,
            tostring(player.supportId)
        )
    )
    s.screenshot("climbed-stairs")
    s.wait()

    -- 3. Walking off the plateau cliff edge drops smoothly with no visual snap and lands at z=0
    placeAtHeight(player, 104, 120, 32)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)

    local _, prevDrawY = player:getDrawPosition()
    local dropDrawDelta = nil
    local fellOff = false

    s.press(KEY_DOWN)
    for _ = 1, 60 do
        s.wait()
        local _, curDrawY = player:getDrawPosition()
        if not fellOff and player.elevation == 0 then
            fellOff = true
            dropDrawDelta = math.abs(curDrawY - prevDrawY)
            s.release(KEY_DOWN)
            s.screenshot("mid-fall")
            s.wait()
            break
        end
        prevDrawY = curDrawY
    end
    s.release(KEY_DOWN)

    s.expect(
        fellOff and dropDrawDelta ~= nil and dropDrawDelta < 4,
        string.format(
            "walking off plateau preserves visual height without snapping (deltaY=%.2fpx)",
            dropDrawDelta or -1
        )
    )

    local landed = s.waitUntil(function()
        return player.z == 0 and not player.isAirborne
    end, 60)
    s.expect(
        landed and player.elevation == 0,
        string.format("falling actor lands cleanly on ground (z=%.2f)", player.z)
    )

    -- 3b. Walking off the east cliff edge (x=176) drops as soon as visual feet leave the rim (no floating past the edge)
    placeAtHeight(player, 170, 104, 32)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    local eastDropX = nil
    s.press(KEY_RIGHT)
    for _ = 1, 30 do
        s.wait()
        if player.elevation == 0 then
            eastDropX = player.x
            s.release(KEY_RIGHT)
            s.screenshot("east-edge-drop")
            s.wait()
            break
        end
    end
    s.release(KEY_RIGHT)
    s.expect(
        eastDropX ~= nil and eastDropX <= 178.5,
        string.format(
            "walking east off plateau drops at the rim instead of hovering (dropX=%.1f, edge=176)",
            eastDropX or -1
        )
    )
    s.waitUntil(function()
        return player.z == 0 and not player.isAirborne
    end, 60)

    -- 4. 16px (2-step) ledge (cols 6..9, row 13 -> x=80..144, y=192..208) blocks walking, but Jump clears it
    placeAtHeight(player, 112, 220, 0)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    s.press(KEY_UP)
    s.wait(25)
    s.release(KEY_UP)
    s.wait(2)
    s.expect(
        player.elevation == 0 and player.y >= 209,
        string.format("16px ledge blocks walking without jumping (y=%.1f, elev=%.0f)", player.y, player.elevation)
    )

    s.press(KEY_UP)
    s.tap(KEY_JUMP, 2)
    local reachedLedge = s.waitUntil(function()
        return player.elevation == 16 and player.y <= 203
    end, 45)
    s.release(KEY_UP)
    local landedOnLedge = reachedLedge
        and s.waitUntil(function()
            return player.elevation == 16 and not player.isAirborne
        end, 45)
    s.wait(2)
    s.expect(
        landedOnLedge,
        string.format("jumping clears 16px ledge and lands on top (y=%.1f, elev=%.0f)", player.y, player.elevation)
    )
    s.screenshot("jumped-ledge")
    s.wait()

    -- 5. Walk cleanly underneath the floating stone block (cols 15..18, rows 5..6 -> x=224..288, y=64..96, base=24px)
    placeAtHeight(player, 256, 110, 0)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    s.press(KEY_UP)
    local reachedUnder = s.waitUntil(function()
        return player.y < 82
    end, 60)
    s.screenshot("under-floating")
    s.wait()
    local clearedNorth = s.waitUntil(function()
        return player.y < 56
    end, 60)
    s.release(KEY_UP)
    s.wait(2)
    s.expect(
        reachedUnder and clearedNorth and player.elevation == 0,
        string.format("player walks cleanly underneath floating block (y=%.1f, elev=%.0f)", player.y, player.elevation)
    )

    -- 6. Shuriken thrown from plateau (elev=32, worldZ=35) flies over ground into taller stone wall (x=304, base=24..top=40)
    placeAtHeight(player, 160, 82, 32)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    -- Aim east at world Y = 82 - 32 = 50 (unprojects back to 82 on the player's plane)
    s.aim(320, 50)
    s.tap(KEY_SECONDARY_ATTACK, 2)
    local spawned = s.waitUntil(function()
        return #realm.projectiles > 0
    end, 10)
    s.expect(spawned, "shuriken spawns from plateau")

    local proj = realm.projectiles[1]
    local flewOverLowGround = false
    local shadowDroppedToGround = false
    local stoppedAtTallWall = false
    local shotShuriken = false
    for _ = 1, 90 do
        s.wait()
        if proj and not proj:isRemoved() then
            if proj.x > 190 and proj.x < 290 then
                flewOverLowGround = true
                if proj.elevation == 0 and proj.z > 24 then
                    shadowDroppedToGround = true
                end
                if not shotShuriken and proj.x > 210 and proj.x < 245 then
                    shotShuriken = true
                    s.screenshot("shuriken-over-ground")
                    s.wait()
                end
            end
        else
            -- Stopped by the tall stone block at x=304 (cols 20..22)
            stoppedAtTallWall = proj ~= nil and proj.x >= 295 and proj.x <= 312
            break
        end
    end
    s.expect(flewOverLowGround, "shuriken thrown from plateau flies over low ground")
    s.expect(shadowDroppedToGround, "shuriken shadow drops to ground elevation while flying over low ground")
    s.expect(
        stoppedAtTallWall,
        string.format("shuriken stops against taller stone wall at x=304 (stopX=%.1f)", proj and proj.x or -1)
    )

    -- 6b. Downhill shuriken from plateau (elev=32, set back from south rim y=128) hits a ground enemy (elev=0)
    local downhillTarget = s.spawn("pointCamoRed", { x = 120, y = 152, ai = false })
    placeAtHeight(downhillTarget, 120, 152, 0)
    placeAtHeight(player, 120, 114, 32)
    Lens.panTo(120, 108, realm.mapQuery)
    s.wait(2)

    local downhillHitsBefore = #s.events(Events.REALM_HIT_LANDED)
    -- Aim directly at the ground enemy's visual torso (120, 146)
    s.aim(120, 146)
    s.tap(KEY_SECONDARY_ATTACK, 2)
    local downhillSpawned = s.waitUntil(function()
        return #realm.projectiles > 0
    end, 10)
    s.expect(downhillSpawned, "downhill shuriken spawns from plateau")

    local dProj = realm.projectiles[1]
    s.expect(
        dProj ~= nil and dProj.dropCoeff > 0,
        string.format("downhill shuriken receives positive dropCoeff (%.5f)", dProj and dProj.dropCoeff or -1)
    )

    local shotDownhillArc = false
    local downhillHitLanded = false
    for _ = 1, 60 do
        s.wait()
        Lens.panTo(120, 108, realm.mapQuery)
        if not shotDownhillArc and dProj and not dProj:isRemoved() and dProj.y >= 136 then
            shotDownhillArc = true
            s.screenshot("downhill-shuriken-arc")
            s.wait()
        end
        if #s.events(Events.REALM_HIT_LANDED) > downhillHitsBefore then
            downhillHitLanded = true
            break
        end
    end
    s.expect(
        downhillHitLanded,
        string.format(
            "downhill shuriken from plateau hits ground enemy (hits=%d, stopY=%.1f, worldZ=%.1f)",
            #s.events(Events.REALM_HIT_LANDED) - downhillHitsBefore,
            dProj and dProj.y or -1,
            dProj and Height.getWorldZ(dProj) or -1
        )
    )
    downhillTarget:markForRemoval()
    s.wait(10)

    -- 6b2. Close-range downhill throw: player right at the rim (y=124) hits an enemy hugging the cliff base (y=138)
    local closeTarget = s.spawn("pointCamoRed", { x = 120, y = 138, ai = false })
    placeAtHeight(closeTarget, 120, 138, 0)
    placeAtHeight(player, 120, 124, 32)
    Lens.panTo(120, 108, realm.mapQuery)
    s.wait(2)
    local closeHitsBefore = #s.events(Events.REALM_HIT_LANDED)
    s.aim(120, 132)
    s.tap(KEY_SECONDARY_ATTACK, 2)
    local closeHit = s.waitUntil(function()
        return #s.events(Events.REALM_HIT_LANDED) > closeHitsBefore
    end, 30)
    s.expect(closeHit, "close-range downhill throw from rim hits enemy hugging cliff base")
    closeTarget:markForRemoval()
    s.wait(10)

    -- 6c. Downhill shuriken aimed at empty lower ground (92, 160 -> apex 0) arcs down and impacts near cursor
    placeAtHeight(player, 120, 114, 32)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    s.aim(92, 160)
    s.tap(KEY_SECONDARY_ATTACK, 2)
    local groundShotSpawned = s.waitUntil(function()
        return #realm.projectiles > 0
    end, 10)
    s.expect(groundShotSpawned, "downhill ground-targeted shuriken spawns")
    local gProj = realm.projectiles[1]
    s.expect(gProj ~= nil and gProj.dropCoeff > 0, "empty lower ground shot receives positive dropCoeff")

    local groundImpacted = s.waitUntil(function()
        return gProj:isRemoved()
    end, 60)
    s.expect(
        groundImpacted and gProj.hitGround == true and gProj.x <= 96 and gProj.y >= 158 and gProj.y <= 172,
        string.format(
            "downhill shuriken impacts ground near cursor (hitGround=%s, pos=%.1f,%.1f)",
            tostring(gProj and gProj.hitGround),
            gProj and gProj.x or -1,
            gProj and gProj.y or -1
        )
    )
    s.wait(10)

    -- 6d. Ground shooter aiming uphill at an elevated plateau enemy stays flat and stops against the cliff wall
    local highEnemy = s.spawn("pointCamoRed", { x = 120, y = 108, ai = false })
    placeAtHeight(highEnemy, 120, 108, 32)
    placeAtHeight(player, 120, 160, 0)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)

    local uphillHitsBefore = #s.events(Events.REALM_HIT_LANDED)
    -- Aim visually at highEnemy on the 32px plateau (120, 108 - 32 = 76)
    s.aim(120, 76)
    s.tap(KEY_SECONDARY_ATTACK, 2)
    local uphillSpawned = s.waitUntil(function()
        return #realm.projectiles > 0
    end, 10)
    s.expect(uphillSpawned, "uphill shuriken spawns from ground")
    local uProj = realm.projectiles[1]
    s.expect(uProj ~= nil and uProj.dropCoeff == 0, "ground shooter aiming uphill keeps dropCoeff == 0 (flat)")

    local stoppedAtCliff = s.waitUntil(function()
        return uProj:isRemoved()
    end, 60)
    s.expect(
        stoppedAtCliff and uProj.y >= 124 and #s.events(Events.REALM_HIT_LANDED) == uphillHitsBefore,
        string.format(
            "flat uphill shuriken stops against cliff wall without hitting plateau enemy (stopY=%.1f, hits=%d)",
            uProj and uProj.y or -1,
            #s.events(Events.REALM_HIT_LANDED) - uphillHitsBefore
        )
    )
    highEnemy:markForRemoval()
    s.wait(10)

    -- 7. Melee swing across a 2-step (16px) height difference misses, while the same 12px distance at equal height hits
    local groundEnemy = s.spawn("pointCamoRed", { x = 112, y = 212, ai = false })
    placeAtHeight(groundEnemy, 112, 212, 0)
    placeAtHeight(player, 112, 200, 16)
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)

    local hitsBefore = #s.events(Events.REALM_HIT_LANDED)
    s.aim(112, 212 - 16)
    s.tap(MOUSE_PRIMARY, 2)
    s.wait(25)
    local hitsAfterMismatch = #s.events(Events.REALM_HIT_LANDED)
    s.expect(
        hitsAfterMismatch == hitsBefore,
        string.format(
            "melee swing across 2-step (16px) height difference misses (hits=%d)",
            hitsAfterMismatch - hitsBefore
        )
    )

    -- Same-height control at the exact same 12px 2D separation
    placeAtHeight(player, 112, 224, 0)
    s.wait(2)
    s.aim(112, 212)
    s.tap(MOUSE_PRIMARY, 2)
    s.wait(25)
    local hitsAfterSameHeight = #s.events(Events.REALM_HIT_LANDED)
    s.expect(
        hitsAfterSameHeight == hitsBefore + 1,
        string.format("melee swing at matching height lands a hit (hits=%d)", hitsAfterSameHeight - hitsBefore)
    )
    groundEnemy:markForRemoval()
    s.wait(2)

    -- 8. Interaction across heights is blocked even when overlapping in 2D, and succeeds at matching height
    local ledgeChest = s.spawnHusk("pointChest", { x = 112, y = 204 })
    placeAtHeight(ledgeChest, 112, 204, 16)
    s.wait(2)
    s.expect(not ledgeChest.opened, "test ledge chest starts closed")

    -- Ground player at y=212 facing up overlaps the chest in 2D (query center y=206, radius=8), blocked only by height
    placeAtHeight(player, 112, 212, 0)
    player:setFacingFromVector(0, -1)
    s.tap(KEY_INTERACT, 2)
    s.wait(4)
    s.expect(not ledgeChest.opened, "ground player cannot interact with chest 16px above despite 2D overlap")

    -- Same-height control: player on the 16px ledge next to the chest opens it
    placeAtHeight(player, 126, 204, 16)
    player:setFacingFromVector(-1, 0)
    s.tap(KEY_INTERACT, 2)
    s.wait(4)
    s.expect(ledgeChest.opened == true, "player at matching height on the ledge opens the chest")
    ledgeChest:markForRemoval()
    s.wait(2)

    -- 9. Chasing NPC at cliff base gives up when player is up on the plateau
    local chaser = s.spawn("pointCamoRed", { x = 104, y = 152, ai = true })
    placeAtHeight(chaser, 104, 152, 0)
    placeAtHeight(player, 104, 136, 0)
    Lens.snapTo(player, realm.mapQuery)
    local startedChasing = s.waitUntil(function()
        return chaser.stateMachine.currentState.stateName == NpcChaseState.STATE_NAME
    end, 30)
    s.expect(startedChasing, "NPC starts chasing player on same ground level")

    -- Move player onto the 32px plateau; NPC at cliff base should give up and stop chasing
    placeAtHeight(player, 104, 104, 32)
    Lens.snapTo(player, realm.mapQuery)
    local gaveUp = s.waitUntil(function()
        local st = chaser.stateMachine.currentState.stateName
        return st == NpcReturnState.STATE_NAME or st == NpcIdleState.STATE_NAME
    end, 30)
    s.expect(
        gaveUp,
        string.format("NPC at cliff base gives up chase (state=%s)", chaser.stateMachine.currentState.stateName)
    )
    s.screenshot("npc-gives-up")
    s.wait()
end
