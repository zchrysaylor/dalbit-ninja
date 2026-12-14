---Fly from Moon Camp to Snow Shrine, exploring the hatch while in flight.
local Flight = require("src.game.hanok.Flight")

---@param s scenario
return function(s)
    local realm, player = s.realm(), s.player()
    local hanok = realm.hanok
    local function snap(name)
        s.wait(2)
        s.screenshot(name)
        s.wait()
    end
    local function walkTo(x)
        local key = player.x < x and KEY_RIGHT or KEY_LEFT
        s.press(key)
        s.waitUntil(function()
            return math.abs(player.x - x) < 2
        end, 100)
        s.release(key)
    end
    local function pass(key)
        s.press(key)
        local started = s.waitUntil(function()
            return Transition.isActive
        end, 60)
        s.release(key)
        assert(started, "could not enter passage from " .. realm.mapData.name)
        s.waitUntil(function()
            return not Transition.isActive
        end, 90)
    end

    realm:loadMap("map-start")
    snap("01-camp")
    walkTo(Flight.sites[1].x)
    pass(KEY_UP)
    s.expect(realm.mapData.name == "hanok-bridge", "walk through the shrine into the Hanok")
    snap("02-bridge")
    s.tap(KEY_INTERACT)
    s.tap(KEY_NAV_LEFT)
    s.tap(KEY_CONFIRM) -- Disguise
    s.tap(KEY_DOWN)
    snap("03-disguise")
    s.tap(KEY_CONFIRM) -- Apply Tea Hut
    s.tap(KEY_CONFIRM) -- Awaken
    snap("04-console")
    s.tap(KEY_CONFIRM) -- Star map
    s.tap(KEY_NAV_RIGHT)
    snap("05-chart")
    s.tap(KEY_CONFIRM)
    s.tap(KEY_MENU)
    s.tap(KEY_HANDBRAKE)
    s.expect(
        s.waitUntil(function()
            return hanok.flight.phase == "flight"
        end, 90),
        "the physical brake starts the plotted flight"
    )
    snap("06-flight")

    walkTo(hanok.area.arrivals.hatch.x)
    pass(KEY_INTERACT)
    snap("07-below-deck")
    pass(KEY_INTERACT)
    local point = hanok:nearby(player)
    s.expect(point and point.via == "hatch", "the ladder returns to the hatch")
    walkTo(hanok.area.stations[1].x)
    s.tap(KEY_HANDBRAKE)
    s.waitUntil(function()
        return hanok.flight.phase == "landed"
    end, 300)
    pass(KEY_DOWN)
    s.expect(
        realm.mapData.name == "map-shrine" and hanok.exterior and hanok.exterior.animOpts.row == 7,
        "the tea hut lands at Snow Shrine"
    )
    snap("08-shrine")
end
