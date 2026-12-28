---@param t TestHarness
return function(t)
    local START_WARP = MapTransitions.warpToTent

    ---Run `fn` with a `PlayState` on `map-start` and fades that reach their midpoint immediately.
    ---@param fn fun(realm: Realm)
    local function withPlayState(fn)
        t.stub(_G, "DEV_MODE", true)
        t.stub(_G, "GStateStack", StateStack.new())
        t.stub(Transition, "fade", function(_, onMidpointFn)
            onMidpointFn()
        end)
        local play = PlayState.new()
        t.defer(function()
            play:exitState()
        end)
        GStateStack:push(play)
        fn(play.realm)
    end

    ---Move the player and step twice: Box2D pairs moved bodies on one step and touches them on the next.
    local function movePlayer(realm, x, y, elevation)
        realm.player:resetForMap(x, y, elevation or 0)
        realm.physics:update(1 / 60)
        realm.physics:update(1 / 60)
    end

    ---Put the player on the tent warp at `elevation`.
    local function standOnWarp(realm, elevation)
        movePlayer(realm, 88, 62, elevation)
    end

    local function select(label)
        local top = GStateStack:peek()
        ---@cast top UnsavedMapState
        local menu = top.menu
        for _, item in ipairs(menu:currentEntry().page.items) do
            if item.label == label then
                return menu:activate(item)
            end
        end
        error("no menu item " .. label)
    end

    t.test("warps trigger only at their own height", function()
        withPlayState(function(realm)
            local function check(elevation)
                standOnWarp(realm, elevation)
                return WarpSpawner.check(realm.player, realm.warps)
            end
            t.eq(check(0), START_WARP, "ground")
            t.eq(check(2 * TILE_Z), nil, "two-step ledge above a ground warp")

            realm.warps[1]:getUserData().apex = 4
            t.eq(check(0), nil, "ground below a raised warp")
            t.eq(check(4 * TILE_Z), START_WARP, "raised warp surface")
        end)
    end)

    t.test("PlayState forwards destApex so warps arrive on or under stacked surfaces", function()
        withPlayState(function(realm)
            Herald.decree(
                Events.REALM_WARP_TRIGGERED,
                { mapName = "test-plateau", destX = 256, destY = 80, destApex = 0 }
            )
            t.eq(realm.mapData.name, "test-plateau")
            t.eq(realm.player.elevation, 0, "apex 0 stays on ground beneath floating block")

            Herald.decree(
                Events.REALM_WARP_TRIGGERED,
                { mapName = "test-plateau", destX = 256, destY = 80, destApex = 4 }
            )
            t.eq(realm.mapData.name, "test-plateau")
            t.eq(realm.player.elevation, Height.toPixels(4), "apex 4 lands on top of floating block")
        end)
    end)

    t.test("Realm:enterMap drives Audio.playMusic on map load, track change, and nil music", function()
        withPlayState(function(realm)
            local calls = {}
            t.stub(Audio, "playMusic", function(path)
                calls[#calls + 1] = path or false
            end)

            local trackA = MapData.new({ version = 1, width = 4, height = 4, properties = { music = "a.flac" } }, "a")
            local trackB = MapData.new({ version = 1, width = 4, height = 4, properties = { music = "b.flac" } }, "b")
            local silent = MapData.new({ version = 1, width = 4, height = 4 }, "s")

            realm:enterMap(trackA)
            realm:enterMap(trackB)
            realm:enterMap(silent)
            t.eq(#calls, 3)
            t.eq(calls[1], "a.flac")
            t.eq(calls[2], "b.flac")
            t.eq(calls[3], false)
        end)
    end)

    t.test("Player:resetForMap leaves the player idle, still, and able to act", function()
        withPlayState(function(realm)
            local player = realm.player
            player:hurt({ x = 0, y = 0, damage = 0, knockbackSpeed = 10, stunDuration = 1, hitstopDuration = 0 })
            player:requestAction(PlayerMeleeState.STATE_NAME, "unarmed")
            player:pressWeaponSlot(Input.ACTION.SECONDARY_ATTACK)
            player:setImpulse(50, 60)
            player:setLinearVelocity(50, 60)
            player:jump()
            t.ok(player.timers:isActive("stun") and not player:canAct(), "stunned")
            t.ok(player.buffer.attack and player.buffer.jump and player.aim, "actions pending")

            player:resetForMap(152, 136, 0)
            t.ok(player:canAct(), "player can act on arrival")
            t.ok(player:canTakeDamage() and not player.timers:isActive("stun"), "damage timers cleared")
            t.ok(player.flashTimer == 0 and next(player.buffer) == nil, "flash and buffer cleared")
            player:releaseWeaponSlot(Input.ACTION.SECONDARY_ATTACK)
            for _ = 1, 5 do
                realm:update(1 / 60)
                t.eq(player.stateMachine.currentState.stateName, PlayerIdleState.STATE_NAME)
                t.eq(#realm.projectiles, 0, "projectiles")
            end
            t.near(player.x, 152, 1e-3, "x")
            t.near(player.y, 136, 1e-3, "y")
        end)
    end)

    local function isPrompting()
        return GStateStack:isTop(UnsavedMapState.STATE_NAME)
    end

    t.test("cancelling the unsaved-map prompt stays put until the player re-enters the warp", function()
        withPlayState(function(realm)
            realm.mapDirty = true
            standOnWarp(realm)
            realm:checkWarps()
            t.ok(isPrompting(), "dirty warp prompts")

            select("Cancel")
            realm:checkWarps()
            t.ok(not isPrompting(), "standing on the warp does not prompt again")
            t.ok(realm.mapData.name == "map-start" and realm:isMapDirty(), "edits are kept")

            movePlayer(realm, 88, 100)
            realm:checkWarps()
            standOnWarp(realm)
            realm:checkWarps()
            t.ok(isPrompting(), "re-entering prompts again")
        end)
    end)

    t.test("the unsaved-map prompt leaves on Save or Discard, and a failed save stays", function()
        withPlayState(function(realm)
            local saveResult, saves = false, 0
            realm.saveMap = function()
                saves = saves + 1
                return saveResult, "stubbed"
            end
            local function choose(label)
                if not isPrompting() then
                    realm:loadMap("map-start")
                    realm.mapDirty = true
                    Herald.decree(Events.REALM_WARP_TRIGGERED, START_WARP)
                end
                select(label)
                return realm.mapData.name
            end

            t.eq(choose("Save"), "map-start", "failed save")
            t.ok(isPrompting(), "failed save keeps the prompt open")
            saveResult = true
            t.eq(choose("Save"), "map-tent", "saved, then left")
            t.ok(not isPrompting(), "save closes the prompt")
            t.eq(choose("Discard"), "map-tent", "discarded, then left")
            t.ok(not isPrompting(), "discard closes the prompt")
            t.eq(saves, 2, "discard does not save")
        end)
    end)

    t.test("boarding the Hanok prompts only when the map is dirty", function()
        withPlayState(function(realm)
            local hanok = realm.hanok
            realm.mapDirty = true
            hanok:go(realm, { level = 0 })
            t.ok(GStateStack:isTop(UnsavedMapState.STATE_NAME), "dirty map prompts")
            select("Cancel")
            t.ok(not hanok:isInterior() and hanok.crossed, "cancel waits outside for the walk key to release")

            realm.mapDirty = false
            hanok:go(realm, { level = 0 })
            t.ok(hanok:isInterior() and GStateStack:isTop(PlayState.STATE_NAME), "clean map boards directly")
        end)
    end)
end
