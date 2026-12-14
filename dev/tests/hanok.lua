local Flight = require("src.game.hanok.Flight")
local interior = require("src.game.hanok.interior")

---@param t TestHarness
return function(t)
    t.test("flight needs a course to depart and a pilot to land", function()
        local f = Flight.new()
        t.ok(not f:plot(2), "plotting requires power")
        t.ok(f:power())
        t.ok(not f:plot(f.berth), "the current berth is not a new destination")
        t.ok(not f:moveBrake(true), "the brake stays locked without a course")
        t.ok(f:plot(3) and f:moveBrake(true), "a valid course enables launch")
        t.ok(not f:plot(2) and not f:moveBrake(false), "the course and brake lock during departure")
        f:update(300)
        t.eq(f.phase, "flight")
        t.eq(f.berth, 1)
        t.ok(f:moveBrake(false))
        f:update(2)
        t.eq(f.phase, "landed")
        t.eq(f.berth, 3)
    end)

    t.test("the archives connect to a separate loft and a gallery flanked by two stores", function()
        local realm = Realm.new()
        local hanok = realm.hanok
        local function at(via)
            local p = hanok.area.arrivals[via]
            return assert(hanok:nearby({ x = p.x, y = p.y, elevation = 0 }), "missing route via " .. via)
        end
        local function travel(point)
            realm:enterMap(interior.arrive(hanok.area, point))
            realm:update(1 / 60)
            return assert(hanok:nearby(realm.player), "no return route from " .. realm.mapData.name)
        end

        realm:enterMap(interior.build(11, 1))
        local down = travel(at("spiral"))
        t.ok(hanok.area.loft)
        t.eq(travel(down).kind, "loft")

        travel(at("annex"))
        t.ok(hanok.area.library)
        for _, entry in ipairs({
            { side = "previous", name = "Cedar store" },
            { side = "next", name = "Relic store" },
        }) do
            local back = travel(at(entry.side))
            t.eq(hanok.area.title, entry.name, entry.side .. " stair")
            travel(back)
            t.ok(hanok.area.library)
        end
        local ladder = travel(at("annex"))
        t.eq(ladder.label, "Planet scrolls", "return to the original ladder")
        realm:destroy()
    end)

    t.test("all Hanok destinations, decks, and special interiors build with valid link arrivals", function()
        for _, site in ipairs(Flight.sites) do
            local outdoor = MapData.load(site.map)
            t.ok(outdoor and outdoor.width > 0 and outdoor.height > 0, "loads landing site " .. site.map)
        end

        local maps = { interior.build(0), interior.build("grounds", 1), interior.build(interior.SHAFT_LEVEL, 1) }
        for level = 1, #interior.decks do
            maps[#maps + 1] = interior.build(level, 1)
            if interior.decks[level].loft then
                maps[#maps + 1] = interior.build(interior.LOFT_LEVEL, level)
            end
        end

        for _, map in ipairs(maps) do
            local area = map.properties.hanok
            t.ok(area, map.name .. " carries hanok area metadata")
            for _, pt in ipairs(area.points) do
                if pt.kind == "link" and pt.via then
                    local dest, dx, dy = interior.arrive(area, pt)
                    t.ok(dest and dx and dy, map.name .. " link '" .. pt.label .. "' resolves arrival")
                end
            end
        end
    end)
end
