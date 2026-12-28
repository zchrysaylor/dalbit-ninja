local interior = require("src.game.hanok.interior")
local serialize = require("src.engine.serialize")

---@param t TestHarness
return function(t)
    local SLOT = "saves/slot1.lua"
    local ATTACK, THROW = Input.ACTION.PRIMARY_ATTACK, Input.ACTION.SECONDARY_ATTACK

    ---Run `fn` with empty in-memory storage, no active save, an empty state stack, and instant fades.
    local function isolated(name, fn)
        t.test(name, function()
            t.stub(Storage, "files", {})
            t.stub(Save, "data", nil)
            t.stub(Save, "slot", nil)
            t.stub(Save, "dirty", false)
            t.stub(_G, "GStateStack", StateStack.new())
            t.stub(Transition, "fade", function(_, onMidpointFn)
                onMidpointFn()
            end)
            Settings.reset()
            t.defer(function()
                while GStateStack:peek() do
                    GStateStack:pop()
                end
                Settings.reset()
            end)
            fn()
        end)
    end

    ---Store a save and return its text.
    ---@param overrides? table Top-level fields to replace.
    ---@return string
    local function store(overrides)
        local text = serialize.lua(Util.merge({
            format = Save.FORMAT,
            checkpoint = { map = "map-shrine", x = 120, y = 160, apex = 0 },
            player = { slots = { [ATTACK] = "shuriken", [THROW] = "unarmed" } },
            hanok = { berth = 3, skin = 7, console = 2 },
            states = {},
        }, overrides))
        Storage.files[SLOT] = text
        return text
    end

    local function press(action)
        GStateStack:handleInput(action, Input.PHASE.PRESSED)
    end

    ---Open the title screen and return it.
    ---@return StartState
    local function openTitle()
        local title = StartState.new()
        GStateStack:push(title)
        return title
    end

    ---Confirm on the title screen and return the realm that starts.
    ---@return Realm
    local function continue()
        openTitle()
        press(Input.ACTION.CONFIRM)
        t.ok(GStateStack:isTop(PlayState.STATE_NAME), "play started")
        t.eq(#GStateStack.states, 1, "the title is gone")
        local play = GStateStack:peek()
        ---@cast play PlayState
        return play.realm
    end

    ---Drop the running game and any loaded save, as quitting does.
    local function quit()
        while GStateStack:peek() do
            GStateStack:pop()
        end
        Save.data, Save.slot = nil, nil
    end

    ---Return the save as stored on "disk".
    local function stored()
        return assert(serialize.parse(assert(Storage.files[SLOT], "a save is stored")))
    end

    local function menuItem(label)
        local menuState = GStateStack:peek()
        ---@cast menuState MenuState
        for _, item in ipairs(menuState.menu:currentEntry().page.items) do
            if item.label == label then
                return item
            end
        end
    end

    isolated("a new game starts at the camp spawn and stores its first checkpoint", function()
        local realm = continue()
        local spawn = realm.mapData.defaultSpawn
        t.eq(realm.mapData.name, "map-start")
        t.near(realm.player.x, spawn.x)
        t.near(realm.player.y, spawn.y)
        t.eq(realm.player.inventory.slots[ATTACK], "unarmed")
        t.eq(stored().checkpoint.map, "map-start")
        t.near(stored().checkpoint.x, spawn.x)
        quit()
        t.eq(openTitle().saveStatus, "ok")
    end)

    isolated("a checkpoint beside the berthed Hanok resumes with the ship present", function()
        local realm = continue()
        realm.hanok:restore({ berth = 3, skin = 7, console = 2 })
        realm.player.inventory.slots[ATTACK] = "shuriken"
        realm:loadMap("map-shrine", 120, 160)
        t.eq(stored().checkpoint.map, "map-shrine")

        quit()
        realm = continue()
        t.eq(realm.mapData.name, "map-shrine")
        t.near(realm.player.x, 120)
        t.near(realm.player.y, 160)
        t.eq(realm.player.inventory.slots[ATTACK], "shuriken")
        local exterior = assert(realm.hanok.exterior, "the ship stands at its berth")
        t.eq(exterior.animOpts.row, 7, "in its saved disguise")
        t.eq(realm.hanok.flight.console, 2)
    end)

    isolated("a checkpoint on or beneath a stacked surface resumes at the same height", function()
        local realm = continue()
        realm:loadMap("test-plateau", 256, 80, 0)
        quit()
        realm = continue()
        t.eq(realm.mapData.name, "test-plateau")
        t.eq(realm.player.elevation, 0, "apex 0 stays on ground beneath floating block")
        t.ok(not realm.player.isAirborne)

        realm:loadMap("test-plateau", 256, 80, 4)
        quit()
        realm = continue()
        t.eq(realm.mapData.name, "test-plateau")
        t.eq(realm.player.elevation, Height.toPixels(4), "apex 4 lands on top of floating block")
        t.ok(not realm.player.isAirborne)
    end)

    isolated("Hanok interiors keep the outdoor checkpoint", function()
        store()
        local realm = continue()
        realm:loadMap("map-shrine", 100, 170)
        local before = Storage.files[SLOT]
        for _, map in ipairs({ interior.build(0), interior.build(9, 3), interior.build("grounds", 1) }) do
            realm:enterMap(map)
            t.ok(realm.hanok:isInterior(), map.name)
            t.eq(Storage.files[SLOT], before, map.name)
        end
        realm:loadMap("map-isle")
        t.eq(stored().checkpoint.map, "map-isle", "checkpoints continue outside")
    end)

    isolated("only the realm being played commits, and only until play ends", function()
        store()
        local realm = continue()
        local before = Storage.files[SLOT]
        local other = Realm.new()
        other:loadMap("map-isle")
        t.eq(Storage.files[SLOT], before, "another realm")
        local mapData, player = realm.mapData, realm.player
        GStateStack:pop()
        Herald.decree(Events.REALM_MAP_ENTERED, mapData, player)
        other:destroy()
        t.eq(Storage.files[SLOT], before, "after exit")
    end)

    isolated("an unknown map falls back to the camp with the ship docked there", function()
        store({ checkpoint = { map = "map-gone", x = 40, y = 40, apex = 2 } })
        local realm = continue()
        t.eq(realm.mapData.name, "map-start")
        t.near(realm.player.x, realm.mapData.defaultSpawn.x)
        t.near(realm.player.y, realm.mapData.defaultSpawn.y)
        t.ok(realm.hanok.exterior, "the ship is reachable")
        t.eq(realm.hanok.flight.skin, 7, "the disguise survives")
    end)

    isolated("a checkpoint outside its map uses the default spawn", function()
        store({ checkpoint = { map = "map-shrine", x = 99999, y = 160, apex = 0 } })
        local realm = continue()
        t.eq(realm.mapData.name, "map-shrine")
        t.near(realm.player.x, realm.mapData.defaultSpawn.x)
    end)

    isolated("a save without a checkpoint starts at the camp and keeps its state", function()
        Save.new(1)
        Save.setState("levers", "l", true)
        Save.flush()
        t.eq(Storage.files[SLOT], nil, "nothing is stored before the first checkpoint")
        GStateStack:push(PlayState.new({ save = true }))
        t.eq(stored().checkpoint.map, "map-start")
        t.eq(stored().states.levers.l, true)
        quit()

        store()
        local data = stored()
        data.checkpoint = nil
        Storage.files[SLOT] = serialize.lua(data)
        local realm = continue()
        t.eq(realm.mapData.name, "map-start")
        t.near(realm.player.x, realm.mapData.defaultSpawn.x)
        t.eq(realm.hanok.flight.skin, 7)
        t.eq(stored().checkpoint.map, "map-start")
    end)

    isolated("unknown weapons and ship parts fall back to defaults", function()
        store({
            player = { slots = { [ATTACK] = "excalibur", [THROW] = 7, unknown_slot = "unarmed" } },
            hanok = { berth = 99, skin = 0, console = 2.5 },
        })
        local realm = continue()
        local slots, flight = realm.player.inventory.slots, realm.hanok.flight
        t.eq(slots[ATTACK], "unarmed")
        t.eq(slots[THROW], "shuriken")
        t.eq(slots["unknown_slot"], nil)
        local defaults = Realm.new()
        for _, field in ipairs({ "berth", "skin", "console" }) do
            t.eq(flight[field], defaults.hanok.flight[field], field)
        end
        defaults:destroy()
    end)

    isolated("a plain PlayState neither reads nor writes the active save", function()
        local before = store()
        t.eq(Save.load(1), "ok")
        local data = Save.data
        GStateStack:push(PlayState.new())
        local play = GStateStack:peek()
        ---@cast play PlayState
        local realm = play.realm
        t.eq(realm.mapData.name, "map-start", "ignores the checkpoint")
        t.eq(realm.hanok.flight.berth, 1)
        realm:loadMap("map-isle")
        Herald.decree(Events.REALM_CHECKPOINT_REACHED)
        t.eq(Save.data, data)
        t.eq(Save.getState("visited", "map-isle"), nil, "plain PlayState does not record visited maps")
        t.eq(Save.dirty, false, "plain PlayState leaves active save clean")
        t.eq(Storage.files[SLOT], before, "no checkpoint is committed to disk")
    end)

    isolated("save-backed play records visited outdoor maps and commits on checkpoint events", function()
        local realm = continue()
        t.eq(Save.getState("visited", "map-start"), true, "initial map recorded in visited")
        t.eq(stored().states.visited["map-start"], true, "initial visited map persisted in first commit")

        realm:loadMap("map-shrine", 100, 160)
        t.eq(Save.getState("visited", "map-shrine"), true, "entered outdoor map recorded in visited")

        local interiorMap = interior.build(0)
        realm:enterMap(interiorMap)
        t.eq(Save.getState("visited", interiorMap.name), nil, "Hanok interior excluded from visited")

        realm:loadMap("map-shrine", 110, 150)
        realm.player:setPosition(140, 175)
        realm.player:syncPosition()
        Herald.decree(Events.REALM_CHECKPOINT_REACHED)
        t.near(stored().checkpoint.x, 140, 0.01, "checkpoint event commits updated player position")
        t.near(stored().checkpoint.y, 175, 0.01)

        local other = Realm.new()
        t.defer(function()
            other:destroy()
        end)
        local foreignShrine = HuskSpawner.spawn(
            { physics = other.physics, behaviorCtx = other:getHuskBehaviorContext() },
            { id = "pointShrine", uid = "foreign_shrine", x = 32, y = 32 }
        )
        realm.player:setPosition(155, 180)
        realm.player:syncPosition()
        Herald.decree(Events.REALM_CHECKPOINT_REACHED, foreignShrine)
        t.near(stored().checkpoint.x, 140, 0.01, "foreign realm checkpoint does not commit played save")
        if foreignShrine then
            foreignShrine:destroy()
        end
    end)

    isolated("confirming never overwrites a corrupt or newer save", function()
        for status, text in pairs({ corrupt = "return {", newer = "return { format = 999 }" }) do
            Storage.files = { [SLOT] = text }
            local title = openTitle()
            t.eq(title.saveStatus, status)
            press(Input.ACTION.CONFIRM)
            t.ok(GStateStack:isTop(MenuState.STATE_NAME), status .. " asks first")
            press(Input.ACTION.CONFIRM) -- focus starts on Cancel
            t.eq(GStateStack:peek(), title, status .. " cancels back to the title")
            t.eq(Storage.files[SLOT], text, status .. " save is untouched")

            press(Input.ACTION.CONFIRM)
            local menuState = GStateStack:peek()
            ---@cast menuState MenuState
            menuItem("Erase and Start").onSelect(menuState.menu)
            t.ok(GStateStack:isTop(PlayState.STATE_NAME), status .. " can be replaced")
            t.eq(#GStateStack.states, 1)
            t.eq(stored().checkpoint.map, "map-start")
            quit()
        end
    end)

    isolated("the title menu offers New Game only when there is a save", function()
        openTitle()
        press(Input.ACTION.BACK)
        t.eq(menuItem("New Game"), nil)
        quit()

        store()
        openTitle()
        press(Input.ACTION.BACK)
        local newGame = assert(menuItem("New Game"))
        local menuState = GStateStack:peek()
        ---@cast menuState MenuState
        newGame.onSelect(menuState.menu)
        menuItem("Erase and Start").onSelect(menuState.menu)
        local play = GStateStack:peek()
        ---@cast play PlayState
        t.eq(play.realm.mapData.name, "map-start")
        t.eq(stored().hanok.berth, 1, "the ship is reset")
    end)

    isolated("the title prompt follows the save status and active device", function()
        local cases = {
            missing = "",
            ok = store(),
            corrupt = "return {",
            newer = "return { format = 999 }",
        }
        local last
        t.stub(Input, "activeDevice", Input.activeDevice)
        t.stub(love.graphics, "printf", function(text)
            last = text
        end)

        for device, button in pairs({ kbm = "Enter", gamepad = "A" }) do
            local seen = {}
            local count = 0
            Input.activeDevice = device
            for status, text in pairs(cases) do
                Storage.files = { [SLOT] = text ~= "" and text or nil }
                openTitle()
                GStateStack:draw()
                t.ok(type(last) == "string" and last ~= "", status .. " draws a prompt")
                t.ok(not last:find("{{", 1, true), status .. " leaves no raw tokens")
                t.ok(last:find(button, 1, true) ~= nil, status .. " names active device button " .. button)
                t.ok(not seen[last], status .. " prompt is distinct for " .. device)
                seen[last] = true
                count = count + 1
                quit()
            end
            t.eq(count, 4, "checked all four save statuses for " .. device)
        end
    end)
end
