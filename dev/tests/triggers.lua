---@param t TestHarness
return function(t)
    local function stubTriggers()
        Triggers.resetEphemeral()
        t.defer(Triggers.resetEphemeral)
    end

    local function makePlayer(x, y, elevation, status)
        status = status or {}
        return {
            x = x,
            y = y,
            elevation = elevation or 0,
            isDead = function()
                return status.dead == true
            end,
            isRemoved = function()
                return status.removed == true
            end,
        }
    end

    local function makeMapData()
        return {
            tileWidth = 16,
            tileHeight = 16,
            worldToCell = function(_, x, y)
                return math.floor(x / 16) + 1, math.floor(y / 16) + 1
            end,
        }
    end

    local function makeSensorActor(col, row, elevation)
        return {
            x = (col - 1) * 16 + 8,
            y = (row - 1) * 16 + 8,
            elevation = elevation or 0,
        }
    end

    t.test("trigger helpers validate ids and parse flat conditions", function()
        t.eq(Triggers.validId("lever_a"), true)
        t.eq(Triggers.validId("lever-a2"), true)
        t.eq(Triggers.validId(""), false)
        t.eq(Triggers.validId("   "), false)
        t.eq(Triggers.validId("bad id"), false)
        t.eq(Triggers.validId("!lever"), false)
        t.eq(Triggers.validId(nil), false)
        t.eq(Triggers.validId(5), false)

        local id, inverted = Triggers.parseCondition("lever_a")
        t.eq(id, "lever_a")
        t.eq(inverted, false)
        id, inverted = Triggers.parseCondition("!lever_a")
        t.eq(id, "lever_a")
        t.eq(inverted, true)
        id, inverted = Triggers.parseCondition("!")
        t.eq(id, nil)
        t.eq(inverted, false)
        id, inverted = Triggers.parseCondition("   ")
        t.eq(id, nil)
        t.eq(inverted, false)
        id, inverted = Triggers.parseCondition("! ")
        t.eq(id, nil)
        t.eq(inverted, false)
        id, inverted = Triggers.parseCondition("!!lever_a")
        t.eq(id, nil)
        t.eq(inverted, false)
        id, inverted = Triggers.parseCondition("a && b")
        t.eq(id, nil)
        t.eq(inverted, false)
    end)

    t.test("triggers set, idempotency, negation, and ephemeral state", function()
        stubTriggers()
        t.stub(Save, "data", nil)
        t.stub(Save, "slot", nil)
        t.stub(Save, "dirty", false)

        local events = {}
        local unhearken = Herald.hearken(Events.REALM_TRIGGER_CHANGED, function(id, value)
            events[#events + 1] = id .. ":" .. tostring(value)
        end)
        t.defer(unhearken)

        t.eq(Triggers.isSet("lever_a"), false)
        t.eq(Triggers.allows({ trigger = "lever_a" }), false)
        t.eq(Triggers.allows({ trigger = "!lever_a" }), true)
        t.eq(Triggers.allows({}), true)
        t.eq(Triggers.allows({ trigger = "!" }), false, "invalid condition fails closed")
        t.eq(
            Triggers.allows({ props = { requireTrigger = "lever_a" } }),
            true,
            "props.requireTrigger is not a spawn gate"
        )
        t.eq(Triggers.validId("map.pointLever.100.100"), true, "dotted fallback uids are valid trigger ids")

        t.eq(Triggers.set("lever_a", true), true)
        t.eq(Triggers.isSet("lever_a"), true)
        t.eq(Triggers.allows({ trigger = "lever_a" }), true)
        t.eq(Triggers.allows({ trigger = "!lever_a" }), false)
        t.eq(#events, 1)
        t.eq(events[1], "lever_a:true")

        t.eq(Triggers.set("lever_a", true), false, "unchanged value is a no-op")
        t.eq(#events, 1, "no broadcast when unchanged")

        -- Overlapping sensors on the same cell both fire independently without overwriting each other.
        local overlapFired = {}
        local overlap = SensorSystem.new(
            {
                { trigger = "s_one", apex = 0, cells = { { x = 1, y = 1 } } },
                { trigger = "s_two", apex = 0, cells = { { x = 1, y = 1 } } },
            },
            MapData.new({ version = 1, width = 4, height = 4 }),
            function(id)
                overlapFired[#overlapFired + 1] = id
            end
        )
        local walker = { x = 8, y = 8, elevation = 0 }
        overlap:update(walker)
        overlap:update(walker)
        t.eq(table.concat(overlapFired, ","), "s_one,s_two", "overlapping sensors both fire once on entry")

        t.eq(Triggers.set("lever_a", false), true)
        t.eq(Triggers.isSet("lever_a"), false)
        t.eq(#events, 2)
        t.eq(events[2], "lever_a:false")

        t.eq(Triggers.set("lever_b", true), true)
        t.eq(Triggers.isSet("lever_b"), true)
        Triggers.resetEphemeral()
        t.eq(Triggers.isSet("lever_b"), false, "resetEphemeral clears ephemeral flags")

        t.fails(function()
            Triggers.set("bad id", true)
        end, "Invalid trigger id")
        t.fails(function()
            ---@diagnostic disable-next-line: param-type-mismatch
            Triggers.set("lever_a", "yes")
        end, "boolean")
    end)

    t.test("triggers persist through Save when active and flush on request", function()
        stubTriggers()
        t.stub(Storage, "files", {})
        t.stub(Save, "data", nil)
        t.stub(Save, "slot", nil)
        t.stub(Save, "dirty", false)
        t.stub(Save, "migrations", {})

        Save.new(1)
        t.ok(Save.data.states.triggers ~= nil, "trigger bucket exists")
        t.ok(Save.data.states.callouts ~= nil, "callout bucket exists")
        Save.commit({
            checkpoint = { map = "map-start", x = 0, y = 0, apex = 0 },
            player = { slots = {} },
        })

        t.eq(Triggers.set("gate", true), true)
        t.eq(Save.dirty, true)
        t.eq(Save.getState("triggers", "gate"), true)
        t.eq(Triggers.isSet("gate"), true)

        t.eq(Triggers.set("gate", true), false)
        t.eq(Save.getState("triggers", "gate"), true)

        t.eq(Triggers.set("gate2", true, { flush = true }), true)
        t.eq(Save.dirty, false, "flush option stores immediately")
        t.eq(Save.load(1), "ok")
        t.eq(Triggers.isSet("gate"), true, "persisted across reload")
        t.eq(Triggers.isSet("gate2"), true, "flushed trigger persisted")

        t.eq(Triggers.set("gate2", false, { flush = true }), true)
        t.eq(Save.getState("triggers", "gate2"), nil)
        t.eq(Save.dirty, false)
        t.eq(Triggers.set("gate2", false), false, "clearing an absent trigger is a no-op")
    end)

    t.test("SensorSystem compiles O(1) cells, separates elevation, and edge-triggers on entry", function()
        local sensors = {
            {
                uid = "s_ground",
                trigger = "ground_zone",
                apex = 0,
                cells = { { x = 2, y = 2, xSpan = 2, ySpan = 2 } },
            },
            {
                uid = "s_raised",
                trigger = "raised_zone",
                apex = 1,
                cells = { { x = 2, y = 2 } },
            },
        }
        local calls = {}
        local system = SensorSystem.new(sensors, makeMapData(), function(id, value)
            calls[#calls + 1] = id .. ":" .. tostring(value)
        end)

        t.eq(system:getCellCount(), 5, "four ground cells plus one raised cell")

        local actor = makeSensorActor(2, 2, 0)
        system:update(actor)
        t.eq(#calls, 1)
        t.eq(calls[1], "ground_zone:true")

        system:update(actor)
        t.eq(#calls, 1, "standing inside never re-fires")

        actor.x, actor.y = (3 - 1) * 16 + 8, (3 - 1) * 16 + 8
        system:update(actor)
        t.eq(#calls, 1, "moving inside the same sensor cluster never re-fires")

        actor.x, actor.y = (4 - 1) * 16 + 8, (4 - 1) * 16 + 8
        system:update(actor)
        t.eq(#calls, 1, "leaving the cluster does not fire")

        actor.x, actor.y = (2 - 1) * 16 + 8, (2 - 1) * 16 + 8
        system:update(actor)
        t.eq(#calls, 2)
        t.eq(calls[2], "ground_zone:true", "re-entry fires again")

        actor.elevation = Height.toPixels(1)
        system:update(actor)
        t.eq(#calls, 3)
        t.eq(calls[3], "raised_zone:true", "same cell at another elevation uses its own layer")

        system:update(actor)
        t.eq(#calls, 3)

        actor.elevation = Height.toPixels(2)
        system:update(actor)
        t.eq(#calls, 3, "empty elevation has no sensor")

        actor.elevation = Height.toPixels(1)
        system:update(actor)
        t.eq(#calls, 4)
        t.eq(calls[4], "raised_zone:true")

        local otherActor = makeSensorActor(2, 2, 0)
        system:update(otherActor)
        t.eq(#calls, 5)
        t.eq(calls[5], "ground_zone:true", "guards are per actor")

        local deadPlayer = makePlayer((2 - 1) * 16 + 8, (2 - 1) * 16 + 8, 0, { dead = true })
        system:update(deadPlayer)
        t.eq(#calls, 5, "dead actors do not trigger sensors")

        system:clear()
        t.eq(system:getCellCount(), 0)
        system:update(otherActor)
        t.eq(#calls, 5, "cleared grid fires nothing")
    end)

    t.test("SensorSystem defaults to setting the named trigger via Triggers", function()
        stubTriggers()
        t.stub(Save, "data", nil)

        local system = SensorSystem.new({
            { trigger = "sensor_flag", cells = { { x = 1, y = 1 } } },
        }, makeMapData())
        system:update(makeSensorActor(1, 1, 0))
        t.eq(Triggers.isSet("sensor_flag"), true)
    end)

    t.test("CalloutSystem uses start/exit hysteresis and fade progress", function()
        stubTriggers()
        t.stub(Save, "data", nil)

        local system = CalloutSystem.new({
            { uid = "c_hyst", type = "callout", x = 0, y = 0, text = "Hello" },
        })
        local entry = system.entries[1]
        t.eq(entry.startRadius, 32)
        t.eq(entry.exitRadius, 48)
        t.eq(entry.wrapWidth, 96)
        t.eq(entry.permanent, false)

        local player = makePlayer(33, 0, 0)
        system:update(player, 1 / 60)
        t.eq(entry.active, false, "outside startRadius does not activate")
        t.eq(entry.shown, false)

        player.x = 31
        system:update(player, 1 / 60)
        t.eq(entry.active, true)
        t.eq(entry.shown, true)
        t.near(entry.progress, 1 / 60 / 0.25)

        player.x = 40
        system:update(player, 1 / 60)
        t.eq(entry.active, true, "stays active between startRadius and exitRadius")

        player.x = 49
        system:update(player, 1 / 60)
        t.eq(entry.active, false, "deactivates past exitRadius")
        t.eq(entry.shown, true, "still visible while fading out")
        t.ok(entry.progress > 0 and entry.progress < 1)

        for _ = 1, 10 do
            system:update(player, 1 / 60)
        end
        t.eq(entry.progress, 0)
        t.eq(entry.shown, false, "hidden once fade finishes")

        player.x = 10
        system:update(player, 0.25)
        t.eq(entry.active, true)
        t.eq(entry.progress, 1)
        t.eq(entry.shown, true)
    end)

    t.test("CalloutSystem gates by elevation, trigger conditions, and dead/removed players", function()
        stubTriggers()
        t.stub(Save, "data", nil)
        Triggers.set("gate", true)

        local system = CalloutSystem.new({
            { uid = "c_gate", type = "callout", x = 0, y = 0, apex = 1, text = "Not yet", trigger = "!gate" },
        })
        local entry = system.entries[1]
        local status = {}
        local player = makePlayer(0, 0, Height.toPixels(1), status)

        system:update(player, 0.25)
        t.eq(entry.active, false, "negated trigger condition blocks activation")

        Triggers.set("gate", false)
        system:update(player, 0.25)
        t.eq(entry.active, true, "elevation matches and condition passes")

        player.elevation = Height.toPixels(1) + 0.5
        system:update(player, 0.06)
        t.eq(entry.active, true, "sub-step elevation tolerance stays active")

        player.elevation = Height.toPixels(1) - 1
        system:update(player, 0.25)
        t.eq(entry.active, false, "elevation mismatch deactivates")

        player.elevation = Height.toPixels(1)
        system:update(player, 0.25)
        t.eq(entry.active, true)

        status.dead = true
        system:update(player, 0.25)
        t.eq(entry.active, false, "dead player hides callouts")

        status.dead = false
        status.removed = true
        system:update(player, 0.25)
        t.eq(entry.active, false, "removed player hides callouts")
    end)

    t.test("CalloutSystem permanent markers persist by uid and fallback x:y:apex key", function()
        stubTriggers()
        t.stub(Storage, "files", {})
        t.stub(Save, "data", nil)
        t.stub(Save, "slot", nil)
        t.stub(Save, "dirty", false)
        t.stub(Save, "migrations", {})
        Save.new(1)

        local marker = { uid = "sign_1", type = "callout", x = 0, y = 0, text = "Read once", permanent = true }
        local system = CalloutSystem.new({ marker })
        local entry = system.entries[1]
        local player = makePlayer(0, 0, 0)

        system:update(player, 0.125)
        t.eq(entry.active, true)
        t.eq(entry.shown, true)
        t.eq(Save.getState("callouts", "sign_1"), true, "first activation persists dismissal")

        player.x = 40
        system:update(player, 0.25)
        t.eq(entry.active, true, "first encounter stays visible until leaving exitRadius")

        player.x = 49
        system:update(player, 1)
        t.eq(entry.active, false)
        t.eq(entry.progress, 0)
        t.eq(entry.shown, false)

        player.x = 0
        system:update(player, 0.25)
        t.eq(entry.active, false, "permanent crumb is suppressed after leaving")

        local reloaded = CalloutSystem.new({ marker })
        reloaded:update(player, 0.25)
        t.eq(reloaded.entries[1].active, false, "permanent dismissal survives reload")

        local fallback = CalloutSystem.new({
            { type = "callout", x = 10, y = 20, apex = 2, text = "Fallback", permanent = true },
        })
        fallback:update(makePlayer(10, 20, Height.toPixels(2)), 0.25)
        t.eq(fallback.entries[1].active, true)
        t.eq(Save.getState("callouts", "10:20:2"), true, "fallback key uses x:y:apex")
    end)

    t.test("CalloutSystem validates radii and draws wrapped resolved prompt tokens", function()
        stubTriggers()
        t.stub(Save, "data", nil)
        t.stub(Input, "activeDevice", "kbm")
        local previousBindings = Input.getBindings()
        Input.setBindings(nil)
        t.defer(function()
            Input.setBindings(previousBindings)
        end)

        t.fails(function()
            CalloutSystem.new({
                { type = "callout", x = 0, y = 0, text = "Too tight", startRadius = 40, exitRadius = 42 },
            })
        end, "exitRadius must be >= startRadius %+ 4")

        t.fails(function()
            CalloutSystem.new({
                { type = "callout", x = 0, y = 0, text = "Too small exit", exitRadius = 35 },
            })
        end, "exitRadius must be >= startRadius %+ 4")

        local wideDefault = CalloutSystem.new({
            { type = "callout", x = 0, y = 0, text = "Wide default", startRadius = 60 },
        })
        t.eq(wideDefault.entries[1].exitRadius, 64, "omitted exitRadius expands past large startRadius")

        local system = CalloutSystem.new({
            {
                uid = "c_draw",
                type = "callout",
                x = 100,
                y = 100,
                text = "Press {{input:interact}}",
                startRadius = 40,
                exitRadius = 44,
                wrapWidth = 80,
            },
        })
        local entry = system.entries[1]
        t.eq(entry.exitRadius, 44)

        local player = makePlayer(100, 100, 0)
        system:update(player, 0.25)

        local wrapped = {}
        local wrapImpl = function(role, text, width)
            wrapped[#wrapped + 1] = { role = role, text = text, width = width }
            return width, { text }
        end
        t.stub(Fonts, "wrap", function(role, text, width)
            return wrapImpl(role, text, width)
        end)
        t.stub(Fonts, "measureHeight", function()
            return 10
        end)
        local printed = {}
        t.stub(Fonts, "print", function(role, text, x, y, opts)
            printed[#printed + 1] = { role = role, text = text, x = x, y = y, opts = opts }
        end)

        system:draw()
        t.eq(wrapped[1].role, "dialogue")
        t.eq(wrapped[1].text, "Press E")
        t.eq(wrapped[1].width, 80)
        t.eq(printed[1].role, "dialogue")
        t.eq(printed[1].text, "Press E")
        t.eq(printed[1].opts.width, 80)
        t.eq(printed[1].opts.align, "center")
        t.ok(printed[1].opts.color[4] > 0, "eased alpha is applied")
        t.ok(printed[1].opts.shadow ~= nil, "shadow color is applied")

        wrapImpl = function(_, text, width)
            return width, { text, "second line" }
        end
        system:draw()
        t.eq(#printed, 3)
        t.eq(printed[2].text, "Press E")
        t.eq(printed[3].text, "second line")
        t.eq(printed[3].y - printed[2].y, 10)
    end)
end
