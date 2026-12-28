local Flight = require("src.game.hanok.Flight")
local fittings = require("src.game.hanok.fittings")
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

    t.test("snapshots restore the ship and ignore unknown values", function()
        local source = Flight.new()
        source.berth, source.skin, source.console = 3, 7, 2
        local target = Flight.new()
        target:restore(source:snapshot())
        t.eq(target.berth, 3)
        t.eq(target.skin, 7)
        t.eq(target.console, 2)
        t.ok(target.shells[7], "the restored disguise is on display")
        t.eq(target.phase, "landed")

        local defaults = Flight.new()
        for _, bad in ipairs({ 0, -1, 1.5, 99, math.huge }) do
            local flight = Flight.new()
            flight:restore({ berth = bad, skin = bad, console = bad })
            t.eq(flight.berth, defaults.berth, "berth " .. bad)
            t.eq(flight.skin, defaults.skin, "skin " .. bad)
            t.eq(flight.console, defaults.console, "console " .. bad)
        end
        defaults:restore({ skin = 6 })
        t.eq(defaults.skin, 6, "fields restore independently")
        t.eq(defaults.berth, 1, "a missing field keeps its default")
    end)

    ---Run `fn` with `device` active, recording every string drawn and the width of every HUD tag.
    local function recordText(device, fn)
        local texts, tagWidths = {}, {}
        local tagSkin = GTheme.hologram.tag
        local printText, drawTag, activeDevice = Fonts.print, rawget(tagSkin, "draw"), Input.activeDevice
        Input.activeDevice = device
        Fonts.print = function(_, text)
            texts[#texts + 1] = text
        end
        tagSkin.draw = function(_, _, _, width)
            tagWidths[#tagWidths + 1] = width
        end
        local ok, err = xpcall(fn, debug.traceback)
        Fonts.print, Input.activeDevice = printText, activeDevice
        tagSkin.draw = drawTag
        if not ok then
            error(err, 0)
        end
        return texts, tagWidths
    end

    t.test("panels and tags name the active device's controls", function()
        local realm = Realm.new()
        t.defer(function()
            realm:destroy()
        end)
        local hanok = realm.hanok
        realm:enterMap(interior.build(0))
        local labels = {
            kbm = { confirm = "Enter", interact = "E", back = "Esc", handbrake = "B", navigate = "Arrows", guide = "M" },
            gamepad = {
                confirm = "A",
                interact = "Y",
                back = "B",
                handbrake = "LB",
                navigate = "D-pad",
                guide = "Select",
            },
        }
        for device, names in pairs(labels) do
            local texts = recordText(device, function()
                for _, mode in ipairs({ "designs", "map", "skins", "guide", "lift", "annexes", "lock", "survey" }) do
                    hanokView.panel(HanokState.new(realm, mode))
                end
                hanokView.panel(HanokState.new(realm, "console", { kind = "console", primary = true }))
            end)
            local all = table.concat(texts, "\n")
            t.ok(not all:find("{{", 1, true), device .. " leaves no raw tokens")
            for _, key in ipairs({ "confirm", "navigate", "back" }) do
                t.ok(all:find(names[key], 1, true), device .. " console help resolves " .. key)
            end

            hanok:interact(realm, { kind = "manual" })
            local card = table.concat(
                recordText(device, function()
                    GStateStack:peek():draw()
                end),
                " "
            )
            GStateStack:pop()
            t.ok(not card:find("{{", 1, true), device .. " pilot card leaves no raw tokens")
            t.ok(card:find(names.back, 1, true), device .. " pilot card names back")
            t.ok(card:find(names.handbrake, 1, true), device .. " pilot card names handbrake")

            local tags, widths = recordText(device, function()
                hanokView.hud(realm)
            end)
            t.eq(#tags, #widths)
            local hasGuide = false
            local scale = math.floor(math.min(View.getScale(), View.getWidth() / 212))
            for i, text in ipairs(tags) do
                t.ok(not text:find("{{", 1, true), device .. " tag leaves no raw tokens: " .. text)
                hasGuide = hasGuide or (text:find(names.guide, 1, true) ~= nil and text:find("Guide", 1, true) ~= nil)
                t.ok(widths[i] > Fonts.measureWidth("small", text, scale), "tag width exceeds text width: " .. text)
            end
            t.ok(hasGuide, device .. " guide tag resolves active device label")
        end
    end)

    t.test("panels name the fixed confirm control, and HUD tags follow rebinds", function()
        local realm = Realm.new()
        local hanok, flight = realm.hanok, realm.hanok.flight
        realm:enterMap(interior.build(0))
        flight:power()
        flight:plot(2)
        local onBrake, nearby = fittings.onBrake, hanok.nearby
        fittings.onBrake = function()
            return true
        end
        hanok.nearby = function()
            return {
                kind = "console",
                label = "Console",
                primary = true,
                x = realm.player.x - 20,
                y = realm.player.y - 20,
            }
        end
        Input.setBindings(nil)
        Input.rebind("gamepad", Input.ACTION.INTERACT, "button:b")
        Input.rebind("kbm", Input.ACTION.PRIMARY_ATTACK, "mouse:3")
        local ok, err = pcall(function()
            local panel = table.concat(
                recordText("gamepad", function()
                    hanokView.panel(HanokState.new(realm, "skins"))
                end),
                "\n"
            )
            t.ok(panel:find("A  Apply", 1, true), "panel confirm")
            local function hud(device)
                return table.concat(
                    recordText(device, function()
                        hanokView.hud(realm)
                    end),
                    "\n"
                )
            end
            t.ok(hud("gamepad"):find("B  ", 1, true), "HUD interact")
            t.ok(hud("kbm"):find("MMB to release", 1, true), "lever click")
        end)
        fittings.onBrake, hanok.nearby = onBrake, nearby
        Input.setBindings(nil)
        realm:destroy()
        t.ok(ok, err)
    end)

    t.test("a gamepad attack never clicks the handbrake under a parked cursor", function()
        local realm = Realm.new()
        local hanok, flight = realm.hanok, realm.hanok.flight
        realm:enterMap(interior.build(0))
        flight:power()
        flight:plot(2)
        local onBrake, activeDevice = fittings.onBrake, Input.activeDevice
        local nearby = hanok.nearby
        fittings.onBrake = function()
            return true
        end
        hanok.nearby = function()
            return { primary = true }
        end
        local function attack(device)
            Input.activeDevice = device
            return hanok:handleInput(realm, Input.ACTION.PRIMARY_ATTACK, Input.PHASE.PRESSED)
        end
        local usedByGamepad, brakeAfterGamepad = attack("gamepad"), flight.brake
        local usedByMouse, brakeAfterMouse = attack("kbm"), flight.brake
        fittings.onBrake, Input.activeDevice = onBrake, activeDevice
        hanok.nearby = nearby
        realm:destroy()
        t.ok(not usedByGamepad and brakeAfterGamepad, "the gamepad attack reaches the player")
        t.ok(usedByMouse and not brakeAfterMouse, "the mouse still works the lever")
    end)
end
