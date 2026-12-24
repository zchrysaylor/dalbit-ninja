---@param t TestHarness
return function(t)
    local START_WARP = MapTransitions.warpToTent

    ---Run `fn` with a `PlayState` on `map-start` and fades that reach their midpoint immediately.
    ---@param fn fun(realm: Realm)
    local function withPlayState(fn)
        local stack, fade, devMode = GStateStack, Transition.fade, DEV_MODE
        local play = nil
        local ok, err = pcall(function()
            DEV_MODE = true
            GStateStack = StateStack.new()
            Transition.fade = function(_, onMidpointFn)
                onMidpointFn()
            end
            play = PlayState.new()
            GStateStack:push(play)
            fn(play.realm)
        end)
        if play then
            play:exitState()
        end
        GStateStack, Transition.fade, DEV_MODE = stack, fade, devMode
        if not ok then
            error(err, 0)
        end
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
        local menu = GStateStack:peek().menu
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

    t.test("PlayState forwards destApex so warps arrive on raised surfaces", function()
        withPlayState(function(realm)
            Herald.decree(
                Events.REALM_WARP_TRIGGERED,
                { mapName = "test-plateau", destX = 128, destY = 120, destApex = 4 }
            )
            t.eq(realm.mapData.name, "test-plateau")
            t.eq(realm.player.elevation, Height.toPixels(4))
        end)
    end)

    t.test("Player:resetForMap clears transient input and combat state", function()
        withPlayState(function(realm)
            local player = realm.player
            player:hurt({ x = 0, y = 0, damage = 0, knockbackSpeed = 10, stunDuration = 1, hitstopDuration = 0 })
            player:requestAction(PlayerMeleeState.STATE_NAME, "unarmed")
            player:pressWeaponSlot(Input.ACTION.SECONDARY_ATTACK)
            player:setImpulse(5, 6)
            player.comboCount = 3
            player.damagedFlashTimer = 0.05
            player.damagedFlashVisible = false
            t.ok(
                player.bufferedAction and player.aim and player.stunTimer > 0 and player.flashTimer > 0,
                "transient state is set up"
            )

            player:resetForMap(88, 100, 0)
            t.eq(player.bufferedAction, nil, "bufferedAction")
            t.eq(player.aim, nil, "aim")
            t.eq(player.damagedFlashVisible, true, "damagedFlashVisible")
            for _, field in ipairs({
                "impulseX",
                "impulseY",
                "comboCount",
                "stunTimer",
                "flashTimer",
                "damagedTimer",
                "damagedFlashTimer",
            }) do
                t.eq(player[field], 0, field)
            end
            t.ok(player:canAct(), "player can act on arrival")
        end)
    end)

    t.test("cancelling the unsaved-map prompt stays put until the player re-enters the warp", function()
        withPlayState(function(realm)
            realm.mapDirty = true
            standOnWarp(realm)
            realm:checkWarps()
            t.ok(GStateStack:isTop(UnsavedMapState.STATE_NAME), "dirty warp prompts")

            select("Cancel")
            realm:checkWarps()
            t.ok(GStateStack:isTop(PlayState.STATE_NAME), "standing on the warp does not prompt again")
            t.ok(realm.mapData.name == "map-start" and realm:isMapDirty(), "edits are kept")

            movePlayer(realm, 88, 100)
            realm:checkWarps()
            standOnWarp(realm)
            realm:checkWarps()
            t.ok(GStateStack:isTop(UnsavedMapState.STATE_NAME), "re-entering prompts again")
        end)
    end)

    t.test("the unsaved-map prompt saves or discards before leaving, and a failed save stays", function()
        withPlayState(function(realm)
            local saveResult, saves = false, 0
            realm.saveMap = function()
                saves = saves + 1
                return saveResult, "stubbed"
            end
            local function warp()
                Herald.decree(Events.REALM_WARP_TRIGGERED, START_WARP)
            end

            realm.mapDirty = true
            warp()
            select("Save")
            t.ok(GStateStack:isTop(UnsavedMapState.STATE_NAME), "failed save keeps the prompt open")
            t.eq(realm.mapData.name, "map-start")
            saveResult = true
            select("Save")
            t.eq(realm.mapData.name, "map-tent", "saved, then left")

            realm:loadMap("map-start")
            realm.mapDirty = true
            warp()
            select("Discard")
            t.eq(realm.mapData.name, "map-tent", "discarded, then left")
            t.eq(saves, 2, "discard does not save")
            t.ok(GStateStack:isTop(PlayState.STATE_NAME), "prompt closed")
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
