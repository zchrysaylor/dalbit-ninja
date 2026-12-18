local Flight = require("src.game.hanok.Flight")
local interior = require("src.game.hanok.interior")
local hanokView = require("src.ui.views.hanokView")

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

    t.test("disguise navigation visits every skin and clamps to the shorter tab", function()
        local realm = Realm.new()
        local panel = HanokState.new(realm, "skins")
        local home, seen = panel.focus, {}
        for _ = 1, #Flight.skins do
            local id = panel.focus
            t.ok(Flight.skins[id] and not seen[id], "one visit per disguise")
            seen[id] = true
            panel:move(0, 1)
            panel:move(0, -1)
            t.eq(panel.focus, id, "back across a page boundary")
            panel:move(0, 1)
        end
        t.eq(panel.focus, home)
        local traditional, playful = unpack(Flight.skinGroups)
        panel:open("skins", traditional.ids[#traditional.ids])
        panel:move(1, 0)
        t.eq(panel.focus, playful.ids[#playful.ids])
        panel:move(-1, 0)
        t.eq(panel.focus, traditional.ids[#playful.ids])
        realm:destroy()
    end)

    t.test("every disguise has a matching sprite row and a single place in the hall", function()
        local realm = Realm.new()
        local hanok = realm.hanok
        local count = #Flight.skins
        t.eq(GArt["hanok-disguises"]:getHeight(), count * 48)
        t.eq(GArt["hanok-models"]:getHeight(), count * 32)
        realm:enterMap(interior.build(9, 3))
        local before = #realm.husks
        for id = 1, count do
            local pad = hanok.area.pads[id]
            for other = 1, id - 1 do
                local previous = hanok.area.pads[other]
                t.ok(pad.y ~= previous.y or math.abs(pad.x - previous.x) >= 18, "separate model footprints")
            end
            hanok:disguise(realm, id)
            hanok:disguise(realm, id)
        end
        -- The starting house was already on display.
        t.eq(#realm.husks, before + count - 1)
        realm:enterMap(interior.build(9, 3))
        t.eq(#realm.husks, before + count - 1, "full hall after re-entry")
        realm:destroy()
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

    t.test("Hologram Hanok panels and HUD draw across every mode", function()
        local realm = Realm.new()
        realm:enterMap(interior.build(0))
        local canvas = love.graphics.newCanvas(320, 180)
        local function draw(name, fn, ...)
            love.graphics.setCanvas(canvas)
            local ok, err = pcall(fn, ...)
            love.graphics.setCanvas()
            t.ok(ok, ("hologram %s draws: %s"):format(name, tostring(err)))
        end
        draw("HUD", hanokView.hud, realm)
        local panels = {
            { "console", { kind = "console", primary = true } },
            { "console", { kind = "console", primary = false } },
            { "designs" },
            { "map" },
            { "skins" },
            { "guide" },
            { "lift" },
            { "annexes" },
            { "lock" },
            { "window" },
            { "survey" },
            { "info", { kind = "info", label = "Note", detail = "Test room notes." } },
        }
        for _, entry in ipairs(panels) do
            local mode, point = entry[1], entry[2]
            draw(mode .. " panel", hanokView.panel, HanokState.new(realm, mode, point))
        end
        local rooms = HanokState.new(realm, "guide")
        rooms.level = 1
        rooms:open("rooms", 1)
        draw("rooms panel", hanokView.panel, rooms)
        canvas:release()
        realm:destroy()
    end)
end
