---Integrated Phase 3 checks on a temporary in-memory map:
---lever -> conditional bridge/NavGraph/sticker, chest + breakable clayPot -> collectible amberOrb,
---NPC dialogue box + post-close grace, camera-pan cutscene, water wading vs bridge crossing,
---sensor/callout wiring, and named-spawn warp resolution.
---@param s scenario
return function(s)
    local realm, player = s.realm(), s.player()

    ---@return MapDef
    local function buildMapDef()
        return {
            version = 1,
            width = 20,
            height = 14,
            tileWidth = 16,
            tileHeight = 16,
            defaultSpawn = { x = 32, y = 208, apex = 0 },
            groundBlock = "sod",
            terrain = {
                { vx = 8, vy = 5, vxSpan = 10, vySpan = 8, type = "water" },
            },
            layers = { ground = {}, overhead = {} },
            sensors = {
                { uid = "phase3_sensor", trigger = "near_lever", apex = 0, cells = { { x = 4, y = 6 } } },
            },
            markers = {
                {
                    uid = "phase3_callout",
                    type = "callout",
                    x = 144,
                    y = 152,
                    apex = 0,
                    text = "Cold water",
                    startRadius = 32,
                    exitRadius = 48,
                },
            },
            stickers = {
                { sprite = "flowers", x = 184, y = 152, apex = 1, trigger = "bridge_open" },
            },
            spawns = {
                husks = {
                    {
                        id = "pointLever",
                        uid = "phase3_lever",
                        x = 72,
                        y = 96,
                        props = { trigger = "bridge_open" },
                    },
                    {
                        id = "pointWoodBridgeH",
                        uid = "phase3_bridge",
                        x = 184,
                        y = 168,
                        apex = 1,
                        trigger = "bridge_open",
                    },
                    {
                        id = "pointChest",
                        uid = "phase3_chest",
                        x = 48,
                        y = 160,
                        props = { cargo = "pointAmberOrb" },
                    },
                    {
                        id = "pointClayPot",
                        uid = "phase3_pot",
                        x = 80,
                        y = 160,
                        props = { hp = 1, cargo = "pointAmberOrb" },
                    },
                },
                souls = {
                    {
                        id = "pointNinjaMageBlack",
                        uid = "phase3_npc",
                        x = 64,
                        y = 44,
                        props = {
                            speaker = "Mage",
                            dialogue = {
                                "The bridge answers the lever.",
                                "Water remembers every step.",
                            },
                        },
                    },
                },
                warps = {},
                barriers = {},
            },
            spawnPoints = {
                { id = "dock", x = 32, y = 208, apex = 0, facing = "left" },
            },
        }
    end

    ---@param uid string
    ---@return Husk?
    local function findHusk(uid)
        for _, husk in ipairs(realm.husks) do
            if husk.uid == uid and not husk:isRemoved() then
                return husk
            end
        end
        return nil
    end

    ---@param uid string
    ---@return Npc?
    local function findSoul(uid)
        for _, soul in ipairs(realm.souls) do
            if soul.uid == uid and not soul:isRemoved() then
                return soul
            end
        end
        return nil
    end

    local function placePlayer(x, y, elevation, direction)
        s.place(player, x, y, elevation or 0)
        if direction then
            player.direction = direction
        end
        Lens.snapTo(player, realm.mapQuery)
        s.wait(2)
    end

    Save.new(1)
    local mapData = MapData.new(buildMapDef(), "phase3-test")
    realm:replaceMapData(mapData, { markClean = true })
    s.wait(2)

    local lever = assert(findHusk("phase3_lever"))
    local chest = assert(findHusk("phase3_chest"))
    local pot = assert(findHusk("phase3_pot"))
    local npc = assert(findSoul("phase3_npc"))
    npc.ai = nil
    npc:changeState(NpcIdleState.STATE_NAME)

    -- 1. Conditional bridge and gated sticker start absent; sensor fires on lever approach.
    s.expect(not Triggers.isSet("bridge_open"), "bridge trigger starts unset")
    s.expect(findHusk("phase3_bridge") == nil, "conditional bridge does not spawn while trigger is unset")
    s.expect(#realm.mapQuery:getPlatforms() == 0, "no bridge platform deck is registered before the lever")
    s.expect(#realm.compiledMap.elevatedStickers == 0, "trigger-gated sticker is skipped on map compile")

    placePlayer(56, 92, 0, "right")
    s.expect(
        realm.interactTarget == lever and realm.interactLabel == "Pull",
        "lever resolves as single interaction target with its prompt label"
    )
    s.expect(Triggers.isSet("near_lever"), "sensor cell sets near_lever on entry")
    s.expect(Save.getState("triggers", "near_lever") == true, "sensor trigger persists in the active save")
    s.screenshot("interaction-prompt")

    local revisionBefore = realm.navGraph.revision
    s.tap(KEY_INTERACT, 2)
    s.wait(2)
    local bridge = findHusk("phase3_bridge")
    s.expect(bridge ~= nil, "pulling the lever spawns the conditional bridge")
    s.expect(
        Triggers.isSet("bridge_open") and Save.getState("triggers", "bridge_open") == true,
        "lever publishes bridge_open"
    )
    s.expect(#realm.mapQuery:getPlatforms() == 1, "conditional bridge registers one platform deck")
    s.expect(realm.navGraph.revision > revisionBefore and realm.navGraph.dirty, "bridge spawn invalidates NavGraph")
    s.expect(#realm.compiledMap.elevatedStickers == 1, "trigger-gated sticker appears after trigger change")
    s.expect(
        realm.mapQuery:terrainFieldAt(184, 152, 0, { maxSupportHeight = 8 }).kind == "ground",
        "bridge cover suppresses water underneath"
    )
    s.expect(realm.mapQuery:terrainFieldAt(144, 152, 0).kind == "water", "water outside bridge footprint remains")
    s.expect(realm.navGraph:ensureBuilt(), "NavGraph rebuilds after bridge spawn")
    local bridgeNode = realm.navGraph:findNearestNode(184, 152, 8)
    s.expect(
        bridgeNode ~= nil and bridgeNode.elevation == 8 and bridgeNode.apex == 1,
        "NavGraph includes the conditional bridge deck at its elevation"
    )

    -- 1b. Toggling the lever OFF despawns the bridge/sticker cleanly, and toggling ON respawns them.
    s.tap(KEY_INTERACT, 2)
    s.wait(2)
    s.expect(not Triggers.isSet("bridge_open"), "pulling the lever again clears bridge_open")
    s.expect(findHusk("phase3_bridge") == nil, "conditional bridge despawns when trigger turns off")
    s.expect(#realm.mapQuery:getPlatforms() == 0, "despawned bridge removes its platform deck")
    s.expect(#realm.compiledMap.elevatedStickers == 0, "trigger-gated sticker disappears when trigger turns off")
    s.tap(KEY_INTERACT, 2)
    s.wait(2)
    bridge = findHusk("phase3_bridge")
    s.expect(bridge ~= nil, "toggling the lever back on respawns the conditional bridge")
    s.expect(#realm.mapQuery:getPlatforms() == 1, "respawned bridge restores its platform deck")
    s.expect(#realm.compiledMap.elevatedStickers == 1, "trigger-gated sticker reappears on second toggle")

    -- 2. Wading in water vs crossing the bridge dry.
    placePlayer(144, 152, 0, "right")
    s.wait(3)
    s.expect(
        player.surfaceKind == "water" and player.immersionDepth == 3 and player.zHeight == player.baseZHeight - 3,
        "player wades in water with immersion depth applied"
    )
    s.expect(realm.calloutSystem.entries[1].active, "proximity callout marker activates near water")
    Lens.snapTo(player, realm.mapQuery)
    s.wait(2)
    s.screenshot("water-immersion-bridge")

    s.place(player, 166, 152, 8)
    player.direction = "right"
    Lens.snapTo(player, realm.mapQuery)
    s.wait(1)
    local stayedDry = player.surfaceKind == "ground"
        and player.immersionDepth == 0
        and player.supportPlatform ~= nil
        and player.supportPlatform.owner == bridge
    s.press(KEY_RIGHT)
    for _ = 1, 20 do
        s.wait(1)
        if
            player.surfaceKind ~= "ground"
            or player.immersionDepth ~= 0
            or player.supportPlatform == nil
            or player.supportPlatform.owner ~= bridge
        then
            stayedDry = false
        end
    end
    s.release(KEY_RIGHT)
    s.expect(player.x > 178, string.format("player walked along the bridge (x=%.1f)", player.x))
    s.expect(stayedDry and player.elevation == 8, "walking over bridge stays dry on the deck without wading")

    -- 3. Chest and breakable clayPot both emit collectible amberOrbs counted in the items bucket.
    placePlayer(34, 155, 0, "right")
    s.expect(
        realm.interactTarget == chest and realm.interactLabel == "Open",
        "chest resolves as single interaction target with Open prompt"
    )
    s.tap(KEY_INTERACT, 2)
    s.expect(chest.opened == true, "interacting opens the chest")
    s.expect(
        s.waitUntil(function()
            return Save.getState("items", "amberOrb") == 1
        end, 90),
        "chest cargo amberOrb is collected and counted in items bucket"
    )
    s.expect(Save.getState("chests", "phase3_chest") == true, "container open state persists in chests bucket")
    s.expect(Save.getState("visited", "amberOrb") == nil, "item counts never pollute visited bucket")

    placePlayer(64, 156, 0, "right")
    s.aimAt(pot)
    s.tap(MOUSE_PRIMARY, 2)
    s.expect(
        s.waitUntil(function()
            return Save.getState("items", "amberOrb") == 2
        end, 120),
        "breaking clayPot drops a collectible amberOrb (items count 2)"
    )
    s.wait(2)
    s.expect(findHusk("phase3_pot") == nil, "broken clayPot is removed")

    -- 4. NPC dialogue box, held-aim cancellation, post-close input buffer clear, and damage grace window.
    placePlayer(48, 40, 0, "right")
    s.expect(
        realm.interactTarget == npc and realm.interactLabel == "Talk",
        "NPC resolves as single interaction target with Talk prompt"
    )
    player.aim = { slot = Input.ACTION.SECONDARY_ATTACK, weaponName = "shuriken", heldTime = 0.25 }
    s.tap(KEY_INTERACT, 2)
    s.expect(GStateStack:isTop(DialogueState.STATE_NAME), "interacting with NPC pushes DialogueState")
    s.expect(player.aim == nil, "opening dialogue cancels any held ranged aim")
    s.wait(30)
    s.screenshot("dialogue-box")
    player.buffer.jump = { timeLeft = 0.5 }
    player.aim = { slot = Input.ACTION.SECONDARY_ATTACK, weaponName = "shuriken", heldTime = 0.25 }
    local guard = 0
    while GStateStack:isTop(DialogueState.STATE_NAME) and guard < 12 do
        s.tap(KEY_CONFIRM, 1)
        guard = guard + 1
    end
    s.expect(not GStateStack:isTop(DialogueState.STATE_NAME), "confirm advances and closes the dialogue")
    s.expect(next(player.buffer) == nil, "closing dialogue clears buffered actions")
    s.expect(player.aim == nil, "closing dialogue cancels held ranged aim")
    s.expect(player.timers:isActive("grace"), "closing dialogue starts post-dialogue grace timer")
    s.expect(not player.timers:isActive("invincible"), "grace timer is separate from damage invincibility")
    s.expect(not player:canTakeDamage(), "player cannot take damage during post-dialogue grace")
    s.waitSeconds(0.4)
    s.expect(player:canTakeDamage(), "player can take damage again after grace expires")

    -- 5. Camera-pan cutscene locks input, pans, restores control and camera.
    placePlayer(48, 120, 0, "right")
    local camRestoreX, camRestoreY = Lens.getPosition()
    local finished, cancelled = false, false
    realm.cutscene:start({
        { type = "lockPlayer", locked = true },
        { type = "panCamera", target = "phase3_bridge", duration = 0.25, hold = 0.05, damping = "fast" },
        { type = "setTrigger", trigger = "cutscene_done", value = true },
        {
            type = "callback",
            fn = function()
                finished = true
            end,
        },
    }, {
        restoreDamping = "medium",
        restoreDuration = 0.2,
        onCancel = function()
            cancelled = true
        end,
    })
    s.expect(realm.cutscene:isActive() and player:isLocked() and not player:canAct(), "cutscene locks the player")
    local heldX = player.x
    s.press(KEY_RIGHT)
    s.wait(10)
    s.release(KEY_RIGHT)
    s.expect(math.abs(player.x - heldX) < 0.01, "locked player ignores movement input during cutscene")
    s.expect(realm.interactTarget == nil, "interaction target clears while cutscene is active")
    s.expect(
        s.waitUntil(function()
            local cx = Lens.getPosition()
            return math.abs(cx - camRestoreX) > 4
        end, 20),
        "panCamera moves the camera during cutscene"
    )
    s.expect(
        s.waitUntil(function()
            return not realm.cutscene:isActive()
        end, 60),
        "cutscene finishes and restores state"
    )
    s.expect(finished and not cancelled, "cutscene completion callback ran")
    s.expect(Triggers.isSet("cutscene_done"), "cutscene setTrigger step published trigger")
    s.expect(not player:isLocked() and player:canAct(), "cutscene restores player control")
    s.expect(
        s.waitUntil(function()
            local cx, cy = Lens.getPosition()
            return math.abs(cx - camRestoreX) < 8 and math.abs(cy - camRestoreY) < 8
        end, 120),
        "camera returns to follow the player after cutscene"
    )

    -- 6. Cutscene interrupted by map load: onCancel runs before arrival placement and zoom resets cleanly.
    local cancelOverwrote = false
    realm.cutscene:start({
        { type = "lockPlayer", locked = true },
        {
            type = "panCamera",
            x = 200,
            y = 140,
            zoom = View.getScale() * 2,
            duration = 0.5,
            onCancel = function()
                cancelOverwrote = true
                player:setPosition(300, 50)
                player:syncPosition()
            end,
        },
    })
    s.wait(2)
    s.expect(not player:canTakeDamage(), "locked player cannot take damage during cutscene")

    -- 7. Named-spawn warp resolution through Realm:loadWarp.
    realm:loadWarp({ mapName = "map-start", spawnId = "from_tent" })
    s.expect(cancelOverwrote, "map load cancels active cutscene and invokes onCancel")
    s.expect(math.abs(Lens.saveCameraState().zoomMultiplier - 1) < 1e-4, "map load resets cutscene zoom multiplier")
    s.expect(
        realm.mapData.name == "map-start"
            and math.abs(player.x - 88) < 0.01
            and math.abs(player.y - 82) < 0.01
            and player.direction == "down",
        "loadWarp resolves named spawn coordinates and facing without cutscene onCancel clobbering arrival"
    )
    realm:loadWarp(MapTransitions.warpToTent)
    s.expect(
        realm.mapData.name == "map-tent"
            and math.abs(player.x - 128) < 0.01
            and math.abs(player.y - 192) < 0.01
            and player.direction == "up",
        "legacy warp destination resolves its named spawn"
    )
end
