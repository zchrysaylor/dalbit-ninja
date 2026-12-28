---Combat checks: melee against an inert enemy (stun, flash, hitstop, knockback), a buffered
---follow-up swing, a quick throw key tap with recoil, throw key hold-to-aim, and thrown hits with and without cover.
---@param s scenario
return function(s)
    local realm = s.realm()
    local player = s.player()

    local function playerState()
        return player.stateMachine.currentState.stateName
    end

    local function isIdle()
        return playerState() == PlayerIdleState.STATE_NAME
    end

    -- 20px right: inside the 16px swing arc plus the enemy's 7px hurtbox, outside contact range
    -- (7 + 5 = 12px) even after the swing's forward lunge
    local enemyOffset = 20
    local enemy = s.spawn("pointCamoRed", { x = player.x + enemyOffset, y = player.y, ai = false })
    s.wait()

    -- melee hit
    s.aimAt(enemy)
    local enemyStartX = enemy.x
    s.tap(MOUSE_PRIMARY)
    s.expect(playerState() == PlayerMeleeState.STATE_NAME, "left click starts a melee swing")
    local hit = s.waitForEvent(Events.REALM_HIT_LANDED, 20)
    s.expect(hit and hit.args[1].source == player, "the swing lands a hit")
    s.expect(enemy:isStunned(), "the hit stuns the enemy")
    s.expect(enemy.flashTimer > 0, "the hit enemy flashes white")
    s.expect(realm.hitstopTimer > 0, "the hit freezes the realm (hitstop)")
    s.screenshot("melee-hit")

    s.expect(
        s.waitUntil(function()
            return not enemy:isStunned()
        end, 30),
        "the enemy recovers from the stun"
    )
    local knockback = enemy.x - enemyStartX
    s.expect(knockback > 4, string.format("the enemy is knocked back (%.1fpx)", knockback))
    local hitCount = #s.events(Events.REALM_HIT_LANDED)
    s.expect(hitCount == 1, string.format("one swing hits the enemy once (%d hits)", hitCount))

    -- buffered follow-up swing
    s.expect(s.waitUntil(isIdle, 60), "the player recovers from the swing")
    s.place(enemy, player.x + enemyOffset, player.y)
    s.aimAt(enemy)
    s.tap(MOUSE_PRIMARY)
    s.waitForEvent(Events.REALM_HIT_LANDED, 20) -- mid-swing
    s.tap(MOUSE_PRIMARY)
    s.expect(player.buffer.attack ~= nil, "a click during a swing is buffered")
    local comboCount = player.comboCount
    s.expect(
        s.waitUntil(function()
            return player.comboCount == comboCount + 1
        end, 40),
        "the buffered click swings again once the swing recovers"
    )

    -- quick throw with recoil, away from the enemy
    s.expect(s.waitUntil(isIdle, 60), "the player recovers from the follow-up swing")
    local projectileCount = #realm.projectiles
    local throwStartX = player.x
    s.aim(player.x - 50, player.y)
    s.tap(KEY_SECONDARY_ATTACK, 2)
    s.expect(playerState() == PlayerThrowState.STATE_NAME, "a quick throw key tap throws")
    s.expect(#realm.projectiles == projectileCount + 1, "the throw spawns a projectile")
    s.expect(s.waitUntil(isIdle, 60), "the player recovers from the throw")
    local recoil = player.x - throwStartX
    s.expect(recoil > 4, string.format("throwing left recoils the player right (%.1fpx)", recoil))

    -- hold to aim, then release to throw
    s.aim(player.x + 40, player.y + 40)
    s.press(KEY_SECONDARY_ATTACK)
    s.expect(
        s.waitUntil(function()
            return player:isAiming()
        end, 30),
        "holding the throw key shows the aim"
    )
    s.expect(player.direction == "downRight", "aiming turns the player toward the cursor")
    s.screenshot("hold-aim")
    s.release(KEY_SECONDARY_ATTACK)
    s.expect(playerState() == PlayerThrowState.STATE_NAME, "releasing the aim throws")
    s.expect(#realm.projectiles == projectileCount + 2, "the aimed throw spawns a projectile")

    -- thrown hit: knockback follows the flight, and a pot in between blocks the next throw
    local function throwAtEnemy()
        s.expect(s.waitUntil(isIdle, 120), "the player is ready to throw")
        s.place(enemy, player.x, player.y + 60)
        s.aimAt(enemy)
        s.tap(KEY_SECONDARY_ATTACK, 2)
        return s.waitForEvent(Events.REALM_HIT_LANDED, math.ceil(s.hz() * 0.5))
    end

    enemy.health = 3
    local thrown = throwAtEnemy()
    s.expect(thrown and thrown.args[1].damageType == Damage.TYPES.PHYSICAL, "an open throw hits the enemy")
    local _, thrownVelocityY = enemy:getLinearVelocity()
    s.expect(thrownVelocityY > 0, string.format("the throw pushes the enemy away (%.0fpx/s)", thrownVelocityY))

    s.expect(s.waitUntil(isIdle, 120), "the player recovers before the covered throw")
    local pot = s.spawnHusk("pointPottedPlant", { x = player.x, y = player.y })
    s.place(pot, player.x, player.y + 52)
    s.expect(not throwAtEnemy(), "a pot shields the enemy behind it")
    s.screenshot("throw-blocked")
end
