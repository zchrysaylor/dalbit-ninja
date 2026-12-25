---@param t TestHarness
return function(t)
    local DT = 1 / 60
    local RIM_X, RIM_Y, GROUND_Y = 128, 120, 150

    t.test("timers start, stop, restart and clear by name", function()
        local timers, finished = Timers.new(), 0
        local opts = {
            onFinish = function()
                finished = finished + 1
            end,
        }
        t.ok(not timers:isActive("a") and timers:remaining("a") == 0, "unknown timer")

        timers:start("a", 1, opts)
        timers:update(0.75)
        t.near(timers:remaining("a"), 0.25)
        timers:start("a", 1, opts)
        t.eq(timers:remaining("a"), 1, "restarted")
        timers:stop("a")
        timers:stop("a")
        t.ok(not timers:isActive("a"), "stopped")

        timers:start("a", 1, opts)
        timers:start("b", 1, opts)
        timers:clear()
        timers:update(2)
        t.ok(not timers:isActive("a") and not timers:isActive("b"), "cleared")
        t.eq(finished, 0, "stop, restart and clear never finish")
    end)

    t.test("timers expire on time despite floating-point remainder", function()
        local timers = Timers.new()
        timers:start("window", 1)
        timers:update(1 - 2e-9)
        t.ok(timers:isActive("window"), "above epsilon")
        timers:update(1.5e-9)
        t.ok(not timers:isActive("window") and timers:remaining("window") == 0, "below epsilon")

        timers:start("window", 0.6)
        for frame = 1, 36 do
            t.ok(timers:isActive("window"), "active before frame " .. frame)
            timers:update(DT)
        end
        t.ok(not timers:isActive("window"), "exactly 36 frames")
    end)

    t.test("timers with no duration finish on the next update", function()
        for _, duration in ipairs({ 0, -1 }) do
            local timers, finished = Timers.new(), 0
            timers:start("a", duration, {
                onFinish = function()
                    finished = finished + 1
                end,
            })
            t.ok(not timers:isActive("a") and timers:remaining("a") == 0, "never active")
            timers:update(DT)
            timers:update(DT)
            t.eq(finished, 1)
        end
    end)

    t.test("onTrigger fires once at triggerAt and onFinish at duration", function()
        local function run(steps)
            local timers, log = Timers.new(), {}
            timers:start("a", 1, {
                triggerAt = 0.25,
                onTrigger = function()
                    table.insert(log, "trigger")
                end,
                onFinish = function()
                    table.insert(log, "finish")
                end,
            })
            for _, dt in ipairs(steps) do
                timers:update(dt)
                table.insert(log, "|")
            end
            return table.concat(log, " ")
        end
        t.eq(run({ 0.125, 0.125, 0.5, 0.25, 1 }), "| trigger | | finish | |")
        t.eq(run({ 5 }), "trigger finish |", "one long step fires both in order")
    end)

    t.test("callbacks fire in start order", function()
        local timers, log = Timers.new(), {}
        for _, name in ipairs({ "d", "b", "a", "c", "b" }) do
            timers:start(name, 1, {
                onFinish = function()
                    table.insert(log, name)
                end,
            })
        end
        timers:update(1)
        t.eq(table.concat(log), "dacb", "a restart moves to the end")
    end)

    t.test("callbacks may start, stop and restart timers", function()
        local timers, log = Timers.new(), {}
        local function record(name)
            return function()
                table.insert(log, name)
            end
        end
        timers:start("first", 1, {
            onFinish = function()
                table.insert(log, "first")
                t.ok(not timers:isActive("stopped"), "due timers already read as inactive")
                timers:start("first", 1, { onFinish = record("first again") })
                timers:start("new", 1, { onFinish = record("new") })
                timers:stop("stopped")
                timers:start("replaced", 2, { onFinish = record("replacement") })
            end,
        })
        timers:start("stopped", 1, { onFinish = record("stopped") })
        timers:start("replaced", 1, { onFinish = record("replaced") })
        timers:start("last", 1, { onFinish = record("last") })

        timers:update(1)
        t.eq(table.concat(log, ","), "first,last")
        t.eq(timers:remaining("first"), 1, "restarted timer keeps its full duration")
        timers:update(1)
        t.eq(table.concat(log, ","), "first,last,first again,new")
        timers:update(1)
        t.eq(table.concat(log, ","), "first,last,first again,new,replacement")

        timers, log = Timers.new(), {}
        timers:start("a", 1, {
            triggerAt = 1,
            onTrigger = function()
                timers:clear()
            end,
            onFinish = record("a"),
        })
        timers:start("b", 1, { onFinish = record("b") })
        timers:update(1)
        t.eq(#log, 0, "clear cancels callbacks still due")
    end)

    t.test("Height.jump(vessel, true) relaunches from the current height and timeToLand matches the arc", function()
        local actor = {
            z = 0,
            elevation = 0,
            isRemoved = function()
                return false
            end,
        }
        t.eq(Height.timeToLand(actor), 0, "grounded")
        t.ok(Height.jump(actor), "grounded jump")
        for _ = 1, 25 do
            Height.updateVertical(actor, DT)
        end
        t.near(Height.timeToLand(actor), 0.6 - 25 * DT, 1e-6, "after 25 frames")

        local z, vz = actor.z, actor.vz
        t.ok(not Height.jump(actor) and actor.vz == vz, "airborne jump is refused by default")
        t.ok(Height.jump(actor, true), "jump from air")
        t.ok(actor.z == z and actor.vz == Height.JUMP_VELOCITY and actor.isAirborne, "launched in place")

        local expected, elapsed = Height.timeToLand(actor), 0
        while actor.isAirborne do
            Height.updateVertical(actor, DT)
            elapsed = elapsed + DT
        end
        t.ok(elapsed >= expected - 1e-6 and elapsed - expected < DT, "lands when predicted")
    end)

    ---Run `fn` with a player standing on the 32px plateau rim of `test-plateau`, isolated from real input.
    ---@param fn fun(realm: Realm, player: Player)
    local function withPlayer(fn)
        local stack, device, getAimStick = GStateStack, Input.activeDevice, Input.getAimStick
        local play = nil
        local ok, err = xpcall(function()
            Input.setHardwareInputEnabled(false)
            Input.activeDevice = "kbm"
            GStateStack = StateStack.new()
            play = PlayState.new()
            GStateStack:push(play)
            play.realm:loadMap("test-plateau", RIM_X, RIM_Y, 4)
            play.realm:update(DT)
            fn(play.realm, play.realm.player)
        end, debug.traceback)
        if play then
            play:exitState()
        end
        Input.setHardwareInputEnabled(true)
        Input.activeDevice = device
        Input.getAimStick = getAimStick
        GStateStack = stack
        if not ok then
            error(err, 0)
        end
    end

    local function step(realm, frames, dt)
        for _ = 1, frames or 1 do
            realm:update(dt or DT)
        end
    end

    local function stepUntil(realm, condition)
        for _ = 1, 120 do
            if condition() then
                return
            end
            step(realm)
        end
        error("condition never met", 2)
    end

    local function walkOffLedge(realm, player)
        t.ok(not player.isAirborne and player.elevation == 32, "starts on the plateau")
        player:setPosition(RIM_X, GROUND_Y)
        step(realm)
        t.ok(player.isAirborne and player.vz <= 0, "falling off the ledge")
    end

    local function swing(player)
        return player:requestAction(PlayerMeleeState.STATE_NAME, "unarmed")
    end

    t.test("coyote time allows one full jump within 0.10s of leaving a ledge", function()
        for _, frames in ipairs({ 0, 5 }) do
            withPlayer(function(realm, player)
                walkOffLedge(realm, player)
                step(realm, frames)
                local z = player.z
                t.ok(player:jump(), "jump after " .. frames .. " more frames")
                t.ok(player.z == z and player.vz == Height.JUMP_VELOCITY, "full jump from the current height")
                t.eq(player.animations.pose, "jump")
                step(realm)
                t.ok(not player.timers:isActive("coyote"), "coyote is spent")
                t.ok(player:jump() and player.animations.pose == "flip", "a coyote jump can still flip")
            end)
        end

        withPlayer(function(realm, player)
            walkOffLedge(realm, player)
            step(realm, 6)
            local vz = player.vz
            t.ok(not player:jump() and player.vz == vz, "rejected after 0.10s")
        end)
    end)

    t.test("a jump stopped by a low ceiling never arms coyote time", function()
        withPlayer(function(realm, player)
            realm:loadMap("test-plateau", 256, 80)
            step(realm)
            player.zHeight = 23 -- 1px below the 24px ceiling
            t.ok(player:jump(), "jumps")
            step(realm)
            t.ok(player.isAirborne and player.vz <= 0, "ceiling stops the first frame")
            t.ok(not player.timers:isActive("coyote") and player.timers:isActive("flip"), "still a jump")
        end)
    end)

    t.test("a late airborne press flips above the buffer window and jumps on landing inside it", function()
        for _, hz in ipairs({ 30, 60, 144 }) do
            local dt = 1 / hz
            withPlayer(function(realm, player)
                local function fallUntilLandingIn(seconds)
                    t.ok(player:jump(), "takes off")
                    repeat
                        step(realm, 1, dt)
                    until player.vz < 0 and Height.timeToLand(player) <= seconds
                end

                fallUntilLandingIn(0.12 + 2 * dt)
                t.ok(Height.timeToLand(player) > 0.12, "above the window")
                t.ok(player:jump() and player.animations.pose == "flip", "flips")

                while player.isAirborne do
                    step(realm, 1, dt)
                end
                fallUntilLandingIn(0.12)
                t.ok(not player:jump() and player.buffer.jump, "buffers")
                while player.isAirborne do
                    step(realm, 1, dt)
                end
                step(realm, 1, dt)
                t.ok(player.isAirborne and player.vz > 0, "jumps on landing at " .. hz .. " Hz")
                t.eq(player.buffer.jump, nil, "consumed")
            end)
        end
    end)

    t.test("every press inside the landing window fires even between ticks", function()
        withPlayer(function(realm, player)
            for tenths = 1, 12 do
                realm:loadMap("test-plateau", RIM_X, GROUND_Y, 0)
                local seconds = tenths / 100
                player.isAirborne, player.wasAirborne = true, true
                player.z = 0.5 * Height.GRAVITY * seconds * seconds
                player:jump()
                stepUntil(realm, function()
                    return not player.isAirborne
                end)
                step(realm)
                t.ok(player.vz > 0, "pressed " .. seconds .. "s before landing")
            end
        end)
    end)

    t.test("jump and attack buffer independently and both run after a swing", function()
        withPlayer(function(realm, player)
            t.ok(swing(player), "swings")
            stepUntil(realm, function()
                local state = player.stateMachine.currentState
                return state.elapsed >= state.weapon.windupDuration + state.weapon.recoveryDuration - 0.05
            end)
            t.ok(not player:jump() and not swing(player), "both are deferred")
            t.ok(player.buffer.jump and player.buffer.attack, "neither replaces the other")

            local combo = player.comboCount
            stepUntil(realm, function()
                return player.isAirborne
            end)
            t.ok(player.vz > 0 and not player.buffer.jump, "jumps first")
            t.ok(player.buffer.attack and player.comboCount == combo, "the attack is still pending")
            step(realm)
            t.eq(player.comboCount, combo + 1, "then attacks in the air")
            t.eq(next(player.buffer), nil, "both consumed")
        end)
    end)

    t.test("buffered requests expire", function()
        withPlayer(function(realm, player)
            player:hurt({ x = 0, y = 0, damage = 0, knockbackSpeed = 0, stunDuration = 0.5, hitstopDuration = 0 })
            player:jump()
            swing(player)
            step(realm, 10)
            t.ok(not player.buffer.jump and player.buffer.attack, "the jump expires first")
            step(realm, 10)
            t.eq(next(player.buffer), nil, "both expired")
        end)
    end)

    t.test("stun and invincibility last their full durations", function()
        withPlayer(function(realm, player)
            local hit = { x = 0, y = 0, damage = 0, knockbackSpeed = 0, stunDuration = 0.25, hitstopDuration = 0 }
            player:hurt(hit)
            step(realm, 15)
            t.eq(player.stateMachine.currentState.stateName, PlayerHurtState.STATE_NAME, "stunned for 15 frames")
            step(realm)
            t.ok(player:canAct() and not player:canTakeDamage(), "recovers while still invincible")
            step(realm, 103)
            t.ok(not player:canTakeDamage(), "invincible for 119 frames")
            step(realm)
            t.ok(player:canTakeDamage(), "vulnerable after 2s")
        end)
    end)

    t.test("gamepad aim follows the stick at any height and falls back to facing", function()
        withPlayer(function(_, player)
            Input.activeDevice = "gamepad"
            local stickX, stickY, isActive = 1, 0, true
            Input.getAimStick = function()
                return stickX, stickY, isActive
            end
            t.eq(player.elevation, 32, "on raised ground")
            local dirX, dirY = player:getAimVector()
            t.near(dirX, 1)
            t.near(dirY, 0, nil, "stick right aims level from raised ground")

            stickX, stickY = 0, -1
            local aim = player:getRangedAim()
            t.near(aim.dirX, 0)
            t.near(aim.dirY, -1)

            isActive = false
            player.direction = "left"
            dirX, dirY = player:getAimVector()
            t.near(dirX, -1)
            t.near(dirY, 0)
        end)
    end)
end
