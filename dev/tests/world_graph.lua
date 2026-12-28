local serialize = require("src.engine.serialize")

---@param t TestHarness
return function(t)
    ---@param extra? table Additional `MapDef` fields.
    ---@return MapData
    local function newMap(extra)
        return MapData.new(Util.merge({ version = 1, width = 8, height = 8 }, extra), "cave")
    end

    ---@param map MapData
    ---@return MapDef
    local function reload(map)
        local parsed, err = serialize.parse(map:serialize())
        assert(not err and type(parsed) == "table", tostring(err))
        return parsed
    end

    t.test("MapData spawnPoints validate, round trip, and support add/remove", function()
        local emptyRaw = reload(newMap())
        t.eq(emptyRaw.spawnPoints, nil, "empty spawnPoints omitted from serialization")
        t.eq(emptyRaw.sensors, nil, "empty sensors omitted from serialization")
        t.eq(emptyRaw.markers, nil, "empty markers omitted from serialization")

        local map = newMap({
            spawnPoints = {
                { id = "from_camp", x = 32, y = 48, apex = 1, facing = "left" },
            },
        })
        map:addSpawnPoint({ id = "from_cave", x = 64, y = 80, facing = "up" })

        local raw = reload(map)
        t.eq(#raw.spawnPoints, 2)
        t.eq(raw.spawnPoints[2].id, "from_cave")
        t.eq(raw.spawnPoints[2].apex, 0, "omitted apex normalizes to 0")
        t.eq(raw.spawnPoints[2].facing, "up")

        local loaded = MapData.new(raw, "cave")
        local spawn = assert(loaded:getSpawnPoint("from_camp"))
        t.eq(spawn.x, 32)
        t.eq(spawn.y, 48)
        t.eq(spawn.apex, 1)
        t.eq(spawn.facing, "left")
        t.eq(loaded:removeSpawnPointNear(32, 48, 1, 4), true, "removed nearby spawn")
        t.eq(loaded:getSpawnPoint("from_camp"), nil, "removed spawn is gone")
        t.eq(loaded:removeSpawnPointNear(200, 200, 0, 4), false, "nothing nearby")

        t.fails(function()
            loaded:addSpawnPoint({ id = "from_cave", x = 16, y = 16 })
        end, "Duplicate spawn point id", "duplicate id")
        t.fails(function()
            loaded:addSpawnPoint({ id = "offmap", x = 999, y = 16 })
        end, "outside map pixel bounds", "out of bounds")
        t.fails(function()
            loaded:addSpawnPoint({ id = "negapex", x = 16, y = 16, apex = -1 })
        end, "non%-negative integer", "negative apex")
        t.fails(function()
            loaded:addSpawnPoint({ id = "fracapex", x = 16, y = 16, apex = 1.5 })
        end, "non%-negative integer", "fractional apex")
        t.fails(function()
            ---@diagnostic disable-next-line: assign-type-mismatch
            loaded:addSpawnPoint({ id = "badface", x = 16, y = 16, facing = "diagonal" })
        end, "invalid facing", "invalid facing")
        t.fails(function()
            loaded:addSpawnPoint({ id = "bad id!", x = 16, y = 16 })
        end, "id must be", "invalid id")
        t.fails(function()
            newMap({
                spawnPoints = {
                    { id = "dup", x = 16, y = 16 },
                    { id = "dup", x = 32, y = 16 },
                },
            })
        end, "Duplicate spawn point id", "duplicate id on load")
    end)

    t.test("Authored maps expose their named spawn points", function()
        local start = MapData.load("map-start")
        local fromTent = assert(start:getSpawnPoint("from_tent"))
        t.eq(fromTent.x, 88)
        t.eq(fromTent.y, 82)
        t.eq(fromTent.apex, 0)
        t.eq(fromTent.facing, "down")

        local tent = MapData.load("map-tent")
        local fromStart = assert(tent:getSpawnPoint("from_start"))
        t.eq(fromStart.x, 128)
        t.eq(fromStart.y, 192)
        t.eq(fromStart.apex, 0)
        t.eq(fromStart.facing, "up")
    end)

    t.test("sensors, markers, and trigger fields round trip with monotonic uidCounters", function()
        local map = newMap({
            sensors = {
                { uid = "cave_sensor_4", trigger = "camp_near", apex = 1, cells = { { x = 2, y = 3, xSpan = 2 } } },
            },
            spawns = {
                husks = { { id = "pointChest", trigger = "quest_start", x = 16, y = 16 } },
                warps = { { id = "warpToTent", trigger = "gate_open", x = 0, y = 0, width = 8, height = 8 } },
            },
            stickers = { { sprite = "flowers", trigger = "seen_flowers", x = 8, y = 8 } },
        })
        map:addSensor({ trigger = "camp_inside", cells = { { x = 1, y = 1, ySpan = 2 } } })
        map:addMarker({
            type = "callout",
            x = 24,
            y = 32,
            text = "Camp",
            startRadius = 16,
            exitRadius = 24,
            wrapWidth = 120,
            permanent = false,
            trigger = "shown_once",
        })

        t.eq(map.sensors[2].uid, "cave_sensor_5", "sensor uid continues above explicit high-water mark")
        t.eq(map.markers[1].uid, "cave_marker_1")
        t.eq(map:withUid({ type = "callout", x = 10, y = 20, text = "Tip" }).uid, "cave.callout.10.20")

        local raw = reload(map)
        t.eq(#raw.sensors, 2)
        t.eq(raw.sensors[1].trigger, "camp_near")
        t.eq(raw.sensors[1].cells[1].xSpan, 2)
        t.eq(raw.sensors[1].apex, 1)
        t.eq(raw.sensors[2].trigger, "camp_inside")
        t.eq(#raw.markers, 1)
        local marker = raw.markers[1]
        t.eq(marker.type, "callout")
        t.eq(marker.text, "Camp")
        t.eq(marker.startRadius, 16)
        t.eq(marker.exitRadius, 24)
        t.eq(marker.wrapWidth, 120)
        t.eq(marker.permanent, false)
        t.eq(marker.trigger, "shown_once")
        t.eq(raw.spawns.husks[1].trigger, "quest_start")
        t.eq(raw.spawns.warps[1].trigger, "gate_open")
        t.eq(raw.stickers[1].trigger, "seen_flowers")

        local loaded = MapData.new(raw, "cave")
        loaded:addSensor({ trigger = "later", cells = { { x = 1, y = 1 } } })
        loaded:addMarker({ type = "callout", x = 8, y = 8, text = "Later" })
        t.eq(loaded.sensors[3].uid, "cave_sensor_6", "reloaded sensor uid stays monotonic")
        t.eq(loaded.markers[2].uid, "cave_marker_2", "reloaded marker uid stays monotonic")

        t.fails(function()
            loaded:addSensor({ trigger = "", cells = { { x = 1, y = 1 } } })
        end, "valid trigger id", "sensor trigger required")
        t.fails(function()
            loaded:addSensor({ trigger = "!bad_sensor", cells = { { x = 1, y = 1 } } })
        end, "valid trigger id", "sensor rejects negated trigger")
        t.fails(function()
            loaded:addSensor({ trigger = "door a", cells = { { x = 1, y = 1 } } })
        end, "valid trigger id", "sensor rejects whitespace in trigger")
        t.fails(function()
            loaded:addSensor({ trigger = "empty", cells = {} })
        end, "cells must be a non%-empty array", "sensor cells non-empty")
        t.fails(function()
            loaded:addSensor({ trigger = "oob", cells = { { x = 8, y = 8, xSpan = 2 } } })
        end, "outside map bounds", "sensor cells in bounds")
        t.fails(function()
            loaded:addSensor({ trigger = "badapex", apex = 0.5, cells = { { x = 1, y = 1 } } })
        end, "non%-negative integer", "sensor integer apex")
        t.fails(function()
            loaded:addMarker({ type = "callout", x = 8, y = 8, text = "Bad", startRadius = 20, exitRadius = 22 })
        end, "exitRadius must be >= startRadius %+ 4", "marker radii guard")
        t.fails(function()
            loaded:addMarker({ type = "callout", x = 8, y = 8, text = "BadDefault", exitRadius = 30 })
        end, "exitRadius must be >= startRadius %+ 4", "marker validates exitRadius alone against default startRadius")
        t.fails(function()
            loaded:addMarker({ type = "callout", x = 8, y = 8, apex = -1, text = "Bad" })
        end, "non%-negative integer", "marker apex guard")
        t.fails(function()
            newMap({ spawns = { husks = { { id = "pointChest", x = 8, y = 8, trigger = "bad expr" } } } })
        end, "valid trigger condition", "MapData.new rejects invalid spawn trigger condition")
        t.fails(function()
            newMap({ stickers = { { sprite = "flowers", x = 8, y = 8, trigger = "!" } } })
        end, "valid trigger condition", "MapData.new rejects invalid sticker trigger condition")
    end)

    t.test("WorldGraph.resolveDestination prefers named spawns and falls back cleanly", function()
        local named = WorldGraph.resolveDestination({ mapName = "map-tent", spawnId = "from_start" })
        t.eq(named.x, 128)
        t.eq(named.y, 192)
        t.eq(named.apex, 0)
        t.eq(named.facing, "up")
        t.eq(named.id, "from_start")

        local tent = MapData.load("map-tent")
        t.stub(_G, "print", function() end)
        local missing = WorldGraph.resolveDestination({ mapName = "map-tent", spawnId = "nowhere" }, tent)
        t.eq(missing.x, tent.defaultSpawn.x)
        t.eq(missing.y, tent.defaultSpawn.y)
        t.eq(missing.apex, 0)

        local coords = WorldGraph.resolveDestination({
            mapName = "map-start",
            destX = 88,
            destY = 82,
            destApex = 2,
            facing = "right",
        })
        t.eq(coords.x, 88)
        t.eq(coords.y, 82)
        t.eq(coords.apex, 2)
        t.eq(coords.facing, "right")

        local start = MapData.load("map-start")
        local outOfBounds = WorldGraph.resolveDestination({
            mapName = "map-start",
            destX = 999,
            destY = 82,
        }, start)
        t.eq(outOfBounds.x, start.defaultSpawn.x)
        t.eq(outOfBounds.y, start.defaultSpawn.y)

        local default = WorldGraph.resolveDestination({ mapName = "map-start" }, start)
        t.eq(default.x, start.defaultSpawn.x)
        t.eq(default.y, start.defaultSpawn.y)
    end)

    t.test("WarpSpawner preserves direct destinations, stable identity, Z height, and trigger gating", function()
        local realm = Realm.new()
        t.defer(function()
            realm:destroy()
        end)
        local map = newMap({
            spawns = {
                warps = {
                    {
                        uid = "direct",
                        destMap = "map-tent",
                        destSpawnId = "from_start",
                        trigger = "gate_open",
                        x = 0,
                        y = 0,
                        width = 16,
                        height = 16,
                    },
                },
            },
        })
        realm:replaceMapData(map)
        local data = realm.warps[1]:getUserData()
        t.eq(data.destination.mapName, "map-tent")
        t.eq(data.destination.spawnId, "from_start")
        t.eq(data.trigger, "gate_open")

        realm.player:resetForMap(8, 8, 0)
        realm.physics:update(1 / 60)
        realm.physics:update(1 / 60)

        local dest = assert(WarpSpawner.check(realm.player, realm.warps))
        t.eq(dest.mapName, "map-tent")
        t.eq(dest.spawnId, "from_start")
        t.eq(
            WarpSpawner.check(realm.player, realm.warps),
            dest,
            "repeated checks return stable reference for touchedWarp guard"
        )

        t.eq(
            WarpSpawner.check(realm.player, realm.warps, function()
                return false
            end),
            nil,
            "disallowed trigger skips warp"
        )
        local allowed = WarpSpawner.check(realm.player, realm.warps, function(trigger)
            return trigger == "gate_open"
        end)
        t.eq(allowed, dest, "allowed trigger returns destination")

        realm.player:resetForMap(8, 8, 2 * TILE_Z)
        realm.physics:update(1 / 60)
        realm.physics:update(1 / 60)
        t.eq(WarpSpawner.check(realm.player, realm.warps), nil, "two-step elevation clears ground warp")

        realm:replaceMapData(newMap({
            spawns = {
                warps = { { id = "warpToTent", x = 0, y = 0, width = 16, height = 16 } },
            },
        }))
        realm.player:resetForMap(8, 8, 0)
        realm.physics:update(1 / 60)
        realm.physics:update(1 / 60)
        t.eq(WarpSpawner.check(realm.player, realm.warps), MapTransitions.warpToTent, "legacy id fallback")
    end)

    t.test("WorldGraph.validateAllMaps passes on authored maps and catches broken links", function()
        local ok, errors = WorldGraph.validateAllMaps()
        t.eq(ok, true, table.concat(errors, "; "))
        t.eq(#errors, 0)
        local names = WorldGraph.listMapNames()
        t.ok(#names > 0, "authored maps discovered")
        for i = 2, #names do
            t.ok(names[i - 1] <= names[i], "map names are sorted")
        end

        local target = newMap({
            spawnPoints = { { id = "entry", x = 32, y = 32, apex = 0, facing = "up" } },
        })
        local broken = newMap({
            spawns = {
                warps = {
                    { destMap = "no-such-map", x = 0, y = 0, width = 8, height = 8 },
                    { destMap = "target", destSpawnId = "missing_spawn", x = 8, y = 0, width = 8, height = 8 },
                    { id = "unknownTransition", x = 16, y = 0, width = 8, height = 8 },
                    { destMap = "target", destX = 999, destY = 16, x = 24, y = 0, width = 8, height = 8 },
                },
            },
        })
        local badOk, badErrors = WorldGraph.validateAllMaps({ target = target, broken = broken })
        t.eq(badOk, false)
        local joined = table.concat(badErrors, "\n")
        t.ok(joined:find("targets missing map 'no%-such%-map'") ~= nil, "catches missing destMap")
        t.ok(joined:find("targets missing spawn 'missing_spawn'") ~= nil, "catches missing spawnId")
        t.ok(joined:find("no valid destination") ~= nil, "catches bad MapTransitions id")
        t.ok(joined:find("outside map 'target'") ~= nil, "catches out-of-bounds legacy destination")
    end)
end
