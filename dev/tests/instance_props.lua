local huskFactory = require("src.vessel.husk.huskFactory")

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
        return assert(loadstring(map:serialize()))()
    end

    ---Run `fn` with temporary default props on the chest scantling.
    local function withChestDefaults(defaults, fn)
        local original = HuskRegistry.pointChest
        HuskRegistry.pointChest = Util.merge(original, { props = defaults })
        local ok, err = pcall(fn)
        HuskRegistry.pointChest = original
        assert(ok, err)
    end

    t.test("placements get map-unique uids and keep explicit ones", function()
        local map = newMap({
            -- A hand-authored uid may sit in any section.
            spawns = { warps = { { id = "w", uid = "cave_husk_7", x = 0, y = 0, width = 8, height = 8 } } },
        })
        map:addSpawn("husks", { id = "pointChest", x = 16, y = 16 })
        map:addSpawn("husks", { id = "pointChest", x = 32, y = 16 })
        map:addSpawn("husks", { id = "pointChest", uid = "vault", x = 48, y = 16 })
        map:addSpawn("souls", { id = "pointCamoRed", x = 16, y = 32 })
        map:addSticker({ sprite = "flowers", x = 8, y = 8 })

        t.eq(map.spawns.husks[1].uid, "cave_husk_8")
        t.eq(map.spawns.husks[2].uid, "cave_husk_9")
        t.eq(map.spawns.husks[3].uid, "vault")
        t.eq(map.spawns.souls[1].uid, "cave_soul_1")
        t.eq(map.stickers[1].uid, "cave_sticker_1")
        t.eq(map:withUid({ id = "pointChest", x = 16, y = 16, apex = 0 }).uid, "cave.pointChest.16.16")
        t.eq(map:withUid({ id = "pointChest", x = 16, y = 16, apex = 4 }).uid, "cave.pointChest.16.16.4", "raised")
    end)

    t.test("uid and nested props round trip without aliasing the source", function()
        local props = { loot = { "key", "coin" }, locked = false }
        local map = newMap({
            stickers = { { sprite = "flowers", uid = "s", x = 8, y = 8, props = props } },
            spawns = {
                husks = { { id = "pointChest", uid = "h", x = 16, y = 16, props = props } },
                warps = { { id = "w", uid = "w", x = 0, y = 0, width = 8, height = 8, props = props } },
            },
        })
        map:addSpawn("souls", { id = "pointCamoRed", uid = "n", x = 16, y = 32, props = props })
        props.loot[1] = "changed"

        local raw = reload(map)
        for uid, record in pairs({
            s = raw.stickers[1],
            h = raw.spawns.husks[1],
            n = raw.spawns.souls[1],
            w = raw.spawns.warps[1],
        }) do
            t.eq(record.uid, uid)
            t.eq(record.props.loot[1], "key", uid .. " nested props")
            t.eq(record.props.locked, false, uid .. " false prop")
        end
        t.eq(MapData.new(raw, "cave"):serialize(), map:serialize(), "serialization is stable")
    end)

    t.test("saving strips empty props and scantling defaults", function()
        withChestDefaults({ locked = true, loot = { "coin" } }, function()
            local map = newMap({ stickers = { { sprite = "flowers", x = 8, y = 8, props = {} } } })
            map:addSpawn("husks", { id = "pointChest", x = 16, y = 16, props = { locked = true, loot = { "coin" } } })
            map:addSpawn("husks", { id = "pointChest", x = 32, y = 16, props = { locked = false, loot = { "coin" } } })

            local raw = reload(map)
            t.eq(raw.stickers[1].props, nil)
            t.eq(raw.spawns.husks[1].props, nil)
            t.eq(raw.spawns.husks[2].props.locked, false)
            t.eq(raw.spawns.husks[2].props.loot, nil)
        end)
    end)

    t.test("scantling default props overlay with map props per spawn", function()
        local scantling = huskFactory.define({
            spriteKey = "ninja-chest-little-blue-closed",
            props = { locked = true, loot = { "coin" } },
        })
        local ctx = { inert = true }
        local a = scantling.spawn(ctx, { id = "x", x = 0, y = 0, props = { locked = false } })
        local b = scantling.spawn(ctx, { id = "x", x = 0, y = 0 })
        a.instanceProps.loot[1] = "changed"
        t.eq(a.instanceProps.locked, false)
        t.eq(b.instanceProps.locked, true)
        t.eq(b.instanceProps.loot[1], "coin", "instances never share default tables")
    end)

    t.test("Realm forwards uid and props onto Vessels and warps", function()
        local realm = Realm.new()
        local map = newMap({
            spawns = {
                husks = {
                    { id = "pointChest", uid = "vault", x = 48, y = 48, props = { loot = { "key" } } },
                    { id = "pointChest", x = 80, y = 48 },
                },
                souls = { { id = "pointCamoRed", x = 48, y = 80, props = { boss = true } } },
                warps = { { id = "w", x = 0, y = 0, width = 8, height = 8, props = { locked = true } } },
            },
        })
        local before = map:serialize()
        realm:replaceMapData(map)

        t.eq(realm.husks[1].uid, "vault")
        t.eq(realm.husks[2].uid, "cave.pointChest.80.48")
        t.eq(realm.souls[1].uid, "cave.pointCamoRed.48.80")
        t.eq(realm.souls[1].instanceProps.boss, true)
        local warp = realm.warps[1]:getUserData()
        t.eq(warp.uid, "cave.w.0.0")
        t.eq(warp.props.locked, true)

        realm.husks[1].instanceProps.loot[1] = "taken"
        t.eq(map:serialize(), before, "runtime mutation and fallback uids never reach the authored map")
        realm:destroy()
    end)
end
