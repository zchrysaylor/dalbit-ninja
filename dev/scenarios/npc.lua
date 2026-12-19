---NPC checks: non-hostile pushable NPC pushed outside its wander zone returns directly home via
---NpcReturnState, melee/shuriken nudges hop and turn to face without damage/effects, interacting
---turns the NPC to face the player, and enemy contact hitboxes do not continuously shove it.
---@param s scenario
return function(s)
    local realm = s.realm()
    local player = s.player()

    local function stateOf(npc)
        return npc.stateMachine.currentState.stateName
    end

    -- Spawn non-hostile ninjaMageBlack to the right of the player
    local homeX = player.x + 14
    local homeY = player.y + 4
    local mage = s.spawn("pointNinjaMageBlack", { x = homeX, y = homeY })
    s.wait()

    s.expect(mage.collider:hasTag("pushable"), "ninjaMageBlack is tagged pushable")
    s.expect(mage.collider:hasTag("interactable"), "ninjaMageBlack is tagged interactable")
    s.expect(mage:hasTag("friendly"), "ninjaMageBlack is tagged friendly")
    s.expect(not mage:hasTag("hostile"), "ninjaMageBlack is not tagged hostile")

    -- 1. Push mage far outside its wanderRadius (24px) by walking into it
    s.press(KEY_RIGHT)
    local pushedFarOut = s.waitUntil(function()
        return mage.x - mage.ai.homeX >= 56
    end, 80)
    s.release(KEY_RIGHT)
    s.expect(
        pushedFarOut and mage:isOutsideWanderRadius(mage:getPosition()),
        string.format("player pushes mage far outside wander radius (dist=%.1fpx)", mage.x - mage.ai.homeX)
    )
    s.screenshot("pushed-outside-zone")

    -- Step south out of the way so the mage has a clear path straight back and stays centered on camera
    s.place(player, mage.ai.homeX + 16, mage.ai.homeY + 32)
    s.wait()

    -- 2. Mage should enter returnHome and walk straight back into its wander zone without inching
    local enteredReturn = s.waitUntil(function()
        return stateOf(mage) == NpcReturnState.STATE_NAME
    end, 200)
    s.expect(enteredReturn, "mage outside its wander zone enters returnHome (" .. stateOf(mage) .. ")")
    s.wait(15)
    s.screenshot("returning-home")

    -- At 40px/s, ~32px back to the 24px radius boundary takes ~50 frames; allow 90 frames total
    -- (inching 8px per 1-3s idle pause would take >400 frames and fail)
    local returnedInTime = s.waitUntil(function()
        return not mage:isOutsideWanderRadius(mage:getPosition())
    end, 90)
    s.expect(
        returnedInTime,
        string.format("mage walks directly back inside wander radius (dist=%.1fpx)", math.abs(mage.x - mage.ai.homeX))
    )
    s.screenshot("back-in-zone")

    -- 3. Melee nudge: hops off ground, turns to face player on landing, deals no damage/flash/hitstop
    mage.ai = nil
    mage:changeState(NpcIdleState.STATE_NAME)
    mage.direction = "right"
    mage:refreshAnimation()
    s.place(player, 120, 120)
    s.place(mage, 140, 120)
    s.wait()

    local startHealth = mage.health
    local preMeleeX = mage.x
    s.aimAt(mage)
    s.tap(MOUSE_PRIMARY)

    local enteredNudge = s.waitUntil(function()
        return stateOf(mage) == NpcHurtState.STATE_NAME
    end, 15)
    s.expect(enteredNudge, "melee nudge enters NpcHurtState")

    local hopPeak = 0
    local capturedHop = false
    for _ = 1, 20 do
        s.wait(1)
        if mage.z > hopPeak then
            hopPeak = mage.z
        end
        if not capturedHop and mage.z >= 2.2 then
            s.screenshot("melee-nudge-hop")
            capturedHop = true
        end
        if stateOf(mage) ~= NpcHurtState.STATE_NAME then
            break
        end
    end

    local meleePush = mage.x - preMeleeX
    s.expect(hopPeak >= 2.5, string.format("melee nudge hops vertically (peak z=%.2fpx)", hopPeak))
    s.expect(mage.z == 0, string.format("mage lands cleanly with z=0 (z=%.2f)", mage.z))
    s.expect(mage.direction == "left", "mage turns to face player after melee nudge (" .. mage.direction .. ")")
    s.expect(meleePush > 2 and meleePush < 16, string.format("melee gently nudges mage (%.1fpx)", meleePush))
    s.expect(mage.health == startHealth, "melee nudge deals no damage")
    s.expect(mage.flashTimer == 0 and realm.hitstopTimer == 0, "melee nudge triggers no flash or hitstop")

    -- 4. Shuriken nudge
    s.waitUntil(function()
        return player.stateMachine.currentState.stateName == PlayerIdleState.STATE_NAME
    end, 40)
    mage.direction = "right"
    mage:refreshAnimation()
    s.place(mage, player.x + 36, player.y)
    s.wait()

    local preThrowX = mage.x
    s.aimAt(mage)
    s.tap(KEY_SECONDARY_ATTACK, 2)
    s.waitUntil(function()
        return #realm.projectiles == 0
    end, 30)
    s.wait(14)
    local shurikenPush = mage.x - preThrowX
    s.expect(
        shurikenPush > 2 and shurikenPush < 16,
        string.format("shuriken gently nudges mage (%.1fpx)", shurikenPush)
    )
    s.expect(mage.z == 0, "mage z returns to 0 after shuriken nudge")
    s.expect(mage.direction == "left", "mage turns to face shuriken source (" .. mage.direction .. ")")
    s.expect(mage.health == startHealth, "shuriken nudge deals no damage")
    s.expect(#s.events(Events.REALM_HIT_LANDED) == 0, "nudging a non-hostile NPC never decrees REALM_HIT_LANDED")

    -- 4b. A second nudge mid-hop blends from the current height instead of snapping z to 0
    mage:nudge({ x = mage.x - 16, y = mage.y, knockbackSpeed = 40, stunDuration = 0.1 })
    s.wait(5)
    local midHopZ = mage.z
    mage:nudge({ x = mage.x - 16, y = mage.y, knockbackSpeed = 40, stunDuration = 0.1 })
    local afterSecondNudgeZ = mage.z
    s.expect(
        midHopZ > 2 and math.abs(afterSecondNudgeZ - midHopZ) < 0.01,
        string.format("second nudge mid-hop preserves z (before=%.2f after=%.2f)", midHopZ, afterSecondNudgeZ)
    )
    s.waitUntil(function()
        return stateOf(mage) ~= NpcHurtState.STATE_NAME
    end, 20)
    s.expect(mage.z == 0, string.format("mage lands at z=0 after chained nudge (z=%.2f)", mage.z))

    -- 5. Interacting turns the NPC to face the player and settles it into idle
    s.place(player, 120, 120)
    player.direction = "right"
    s.place(mage, 134, 120)
    mage.direction = "right"
    mage:refreshAnimation()
    s.wait()

    s.tap(KEY_INTERACT)
    s.wait(2)
    s.expect(mage.direction == "left", "interacting turns mage to face player (" .. mage.direction .. ")")
    s.expect(stateOf(mage) == NpcIdleState.STATE_NAME, "interacting leaves mage in idle (" .. stateOf(mage) .. ")")
    s.screenshot("interact-face-player")

    -- 6. Regression: hostile enemy contact hitbox touching mage must not nudge it every frame
    s.place(player, 100, 120)
    s.place(mage, 140, 120)
    local camo = s.spawn("pointCamoRed", { x = 150, y = 124 })
    camo.ai = nil
    camo:changeState(NpcIdleState.STATE_NAME)
    s.wait()

    local contactStartX, contactStartY = mage:getPosition()
    local hurtFrames = 0
    for _ = 1, 30 do
        s.wait(1)
        if stateOf(mage) == NpcHurtState.STATE_NAME then
            hurtFrames = hurtFrames + 1
        end
    end
    local dx = mage.x - contactStartX
    local dy = mage.y - contactStartY
    local contactDrift = math.sqrt(dx * dx + dy * dy)
    s.expect(hurtFrames == 0, string.format("enemy contact hitbox never nudges mage (hurtFrames=%d)", hurtFrames))
    s.expect(contactDrift < 4, string.format("mage is not shoved away by enemy contact (drift=%.1fpx)", contactDrift))
end
