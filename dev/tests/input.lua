---@param t TestHarness
return function(t)
    local ACTION = Input.ACTION
    local CONTEXT = Input.CONTEXT

    local context = CONTEXT.GAMEPLAY
    ---@type string[]
    local dispatched = {}

    ---Start from default bindings with nothing held and a stack that records dispatched actions.
    local function reset()
        Input.resetState()
        Input.setBindings(nil)
        context = CONTEXT.GAMEPLAY
        dispatched = {}
    end

    local function case(name, fn)
        t.test(name, function()
            reset()
            ---@diagnostic disable-next-line: missing-fields
            t.stub(_G, "GStateStack", {
                peek = function()
                    return { inputContext = context }
                end,
                handleInput = function(_, action, phase)
                    table.insert(dispatched, action .. ":" .. phase)
                end,
            })
            t.defer(reset)
            fn()
        end)
    end

    local function expectDispatched(expected, label)
        t.eq(table.concat(dispatched, ","), expected, label)
        dispatched = {}
    end

    local function expectDirection(x, y, moving, label)
        local dirX, dirY, isMoving = Input.getDirection()
        t.eq(dirX, x, label .. " x")
        t.eq(dirY, y, label .. " y")
        t.eq(isMoving, moving, label .. " isMoving")
    end

    ---Start a capture that records its results.
    local function capture(device)
        local results = { count = 0 }
        Input.beginCapture(device, function(binding)
            results.count = results.count + 1
            results.binding = binding
        end)
        return results
    end

    case("WASD, arrows, D-pad, and left stick all drive getDirection", function()
        local directions = {
            { 0, -1, keys = { "w", "up" }, button = "dpup", axis = "lefty" },
            { 0, 1, keys = { "s", "down" }, button = "dpdown", axis = "lefty" },
            { -1, 0, keys = { "a", "left" }, button = "dpleft", axis = "leftx" },
            { 1, 0, keys = { "d", "right" }, button = "dpright", axis = "leftx" },
        }
        for _, d in ipairs(directions) do
            for _, key in ipairs(d.keys) do
                Input:keyPressed(key)
                expectDirection(d[1], d[2], true, key)
                Input:keyReleased(key)
                expectDirection(0, 0, false, key .. " released")
            end
            Input:gamepadPressed(d.button)
            expectDirection(d[1], d[2], true, d.button)
            Input:gamepadReleased(d.button)
            Input:gamepadAxis(d.axis, (d[1] + d[2]) * 0.7)
            expectDirection(d[1], d[2], true, d.axis)
            Input:gamepadAxis(d.axis, 0)
            expectDirection(0, 0, false, d.axis .. " released")
        end

        Input:keyPressed("w")
        Input:keyPressed("d")
        expectDirection(1, -1, true, "diagonal")
        Input:keyPressed("a")
        expectDirection(0, -1, true, "opposites cancel")
    end)

    case("both devices dispatch presses and releases", function()
        Input:keyPressed("space")
        Input:keyReleased("space")
        Input:gamepadPressed("a")
        Input:gamepadReleased("a")
        expectDispatched("jump:pressed,jump:released,jump:pressed,jump:released")

        Input:mousePressed(2)
        t.eq(Input.isActionDown(ACTION.SECONDARY_ATTACK), true)
        t.eq(Input.isActionDown(ACTION.SECONDARY_ATTACK, CONTEXT.UI), false)
        Input:mouseReleased(2)
        Input:keyPressed("f")
        t.eq(Input.isActionDown(ACTION.SECONDARY_ATTACK, CONTEXT.GAMEPLAY), true)
    end)

    case("key repeats only reach UI navigation", function()
        Input:keyPressed("w")
        Input:keyPressed("w", true)
        expectDispatched("move_up:pressed")
        context = CONTEXT.UI
        Input:keyPressed("w", true)
        expectDispatched("navigate_up:pressed")

        Input:keyPressed("e")
        Input:keyPressed("return")
        expectDispatched("interact:pressed,confirm:pressed")
        Input:keyPressed("e", true)
        Input:keyPressed("return", true)
        expectDispatched("", "only navigation repeats")
    end)

    case("Cmd/Ctrl+S saves in the editor", function()
        context = CONTEXT.EDITOR
        Input:keyPressed("s")
        Input:keyReleased("s")
        expectDispatched("")
        for _, modifier in ipairs({ "lgui", "rgui", "lctrl", "rctrl" }) do
            Input:keyPressed(modifier)
            Input:keyPressed("s")
            expectDispatched("editor_save:pressed", modifier)
            Input:keyReleased("s")
            Input:keyReleased(modifier)
        end
    end)

    case("rebind replaces the primary and keeps alternates", function()
        local custom = Util.deepCopy(Input.DEFAULT_BINDINGS)
        Input.setBindings(custom)
        t.eq(Input.rebind("kbm", ACTION.MOVE_UP, "key:i"), true)
        t.eq(table.concat(Input.getBindings().kbm[ACTION.MOVE_UP], ","), "key:i,key:up")
        t.eq(custom.kbm[ACTION.MOVE_UP][1], "key:w", "caller table is not aliased")
        t.eq(Input.DEFAULT_BINDINGS.kbm[ACTION.MOVE_UP][1], "key:w", "defaults untouched")

        Input:keyPressed("w")
        expectDirection(0, 0, false, "old key")
        Input:keyPressed("i")
        expectDirection(0, -1, true, "new key")

        t.eq(Input.rebind("kbm", ACTION.MOVE_UP, "key:up"), true)
        t.eq(table.concat(Input.getBindings().kbm[ACTION.MOVE_UP], ","), "key:up,key:i", "own alternate swaps")
        t.eq(Input.rebind("kbm", ACTION.MOVE_UP, "key:up"), true)
        t.eq(table.concat(Input.getBindings().kbm[ACTION.MOVE_UP], ","), "key:up,key:i", "same binding is a no-op")
    end)

    case("rebind swaps a conflicting primary and removes a conflicting alternate", function()
        local custom = Util.deepCopy(Input.DEFAULT_BINDINGS)
        Input.setBindings(custom)
        t.eq(Input.rebind("kbm", ACTION.JUMP, "key:e"), true)
        local swapped = Input.getBindings()
        t.eq(swapped.kbm[ACTION.JUMP][1], "key:e")
        t.eq(swapped.kbm[ACTION.INTERACT][1], "key:space")
        Input:keyPressed("e")
        Input:keyPressed("space")
        expectDispatched("jump:pressed,interact:pressed")

        t.eq(Input.rebind("kbm", ACTION.JUMP, "key:f"), true)
        t.eq(table.concat(Input.getBindings().kbm[ACTION.SECONDARY_ATTACK], ","), "mouse:2", "alternate is removed")
        Input:keyPressed("f")
        expectDispatched("jump:pressed")
        Input:keyReleased("e")
        Input:keyPressed("e")
        expectDispatched("", "the replaced key does nothing")

        t.eq(Input.rebind("gamepad", ACTION.JUMP, "axis:triggerright+"), true)
        t.eq(Input.getBindings().gamepad[ACTION.SECONDARY_ATTACK][1], "button:a")
    end)

    case("rebind rejects reserved, wrong-device, and unknown input", function()
        local custom = Util.deepCopy(Input.DEFAULT_BINDINGS)
        Input.setBindings(custom)
        for _, key in ipairs({ ".", ",", "tab", "escape", "return", "kpenter" }) do
            t.eq(Input.rebind("kbm", ACTION.JUMP, "key:" .. key), false, key)
        end
        for _, binding in ipairs({ "button:start", "button:guide", "key:j", "mouse:1", "axis:leftx" }) do
            t.eq(Input.rebind("gamepad", ACTION.JUMP, binding), false, binding)
        end
        for _, binding in ipairs({ "button:b", "axis:leftx+", "j", "" }) do
            t.eq(Input.rebind("kbm", ACTION.JUMP, binding), false, binding)
        end
        t.eq(Input.rebind("kbm", ACTION.CONFIRM, "key:j"), false, "fixed action")
        ---@diagnostic disable-next-line: param-type-mismatch
        t.eq(Input.rebind("touch", ACTION.JUMP, "key:j"), false, "unknown device")
        local active = Input.getBindings()
        t.eq(active.kbm[ACTION.JUMP][1], "key:space")
        t.eq(active.gamepad[ACTION.JUMP][1], "button:a")
    end)

    case("UI inherits interact and directory unless a fixed binding shadows them", function()
        context = CONTEXT.UI
        Input:keyPressed("e")
        Input:gamepadPressed("back")
        expectDispatched("interact:pressed,directory:pressed")

        Input.rebind("kbm", ACTION.INTERACT, "key:j")
        Input:keyPressed("j")
        expectDispatched("interact:pressed")

        Input.rebind("kbm", ACTION.INTERACT, "key:w")
        Input:keyPressed("w")
        Input:keyPressed("escape")
        Input:gamepadPressed("a")
        Input:gamepadPressed("b")
        expectDispatched("navigate_up:pressed,back:pressed,confirm:pressed,back:pressed")
    end)

    case("capture swallows the captured press and its release", function()
        context = CONTEXT.UI
        local key = capture("kbm")
        Input:keyPressed("w", true)
        t.eq(key.count, 0, "repeat ignored")
        Input:keyPressed("w")
        t.eq(key.binding, "key:w")
        Input:keyPressed("w", true)
        Input:keyReleased("w")

        local mouse = capture("kbm")
        Input:mousePressed(1)
        Input:mouseReleased(1)
        t.eq(mouse.binding, "mouse:1")

        local button = capture("gamepad")
        Input:gamepadPressed("b")
        Input:gamepadReleased("b")
        t.eq(button.binding, "button:b")
        expectDispatched("")

        Input:gamepadPressed("b")
        expectDispatched("back:pressed", "capture ended")
        t.eq(key.count + mouse.count + button.count, 3, "each callback ran once")
    end)

    case("Escape and Start cancel a capture on either device", function()
        for _, device in ipairs({ "kbm", "gamepad" }) do
            local byKey = capture(device)
            Input:keyPressed("escape")
            Input:keyReleased("escape")
            t.eq(byKey.count, 1)
            t.eq(byKey.binding, nil)

            local byButton = capture(device)
            Input:gamepadPressed("start")
            Input:gamepadReleased("start")
            t.eq(byButton.count, 1)
            t.eq(byButton.binding, nil)
        end
        expectDispatched("")
    end)

    case("cancelCapture ends a capture once and is otherwise harmless", function()
        Input.cancelCapture()
        local results = capture("gamepad")
        Input.cancelCapture()
        Input.cancelCapture()
        t.eq(results.count, 1)
        t.eq(results.binding, nil)
        Input:gamepadPressed("a")
        expectDispatched("jump:pressed", "input reaches the game again")
    end)

    case("capture ignores reserved bindings and the other device", function()
        local kbm = capture("kbm")
        for _, key in ipairs({ ".", ",", "tab", "return" }) do
            Input:keyPressed(key)
            Input:keyReleased(key)
        end
        Input:gamepadPressed("a")
        Input:gamepadReleased("a")
        Input:gamepadAxis("triggerright", 1)
        Input:gamepadAxis("triggerright", 0)
        t.eq(kbm.count, 0)
        Input:keyPressed("j")
        t.eq(kbm.binding, "key:j")

        local pad = capture("gamepad")
        Input:keyPressed("k")
        Input:mousePressed(1)
        Input:gamepadPressed("guide")
        t.eq(pad.count, 0)
        Input:gamepadPressed("rightshoulder")
        t.eq(pad.binding, "button:rightshoulder")
        expectDispatched("")
    end)

    case("capture suppresses the :q quit command", function()
        local quits = 0
        t.stub(love.event, "quit", function()
            quits = quits + 1
        end)
        Input:textInput(":")
        capture("kbm")
        Input:textInput(":")
        Input:textInput("q")
        Input:keyPressed("q")
        Input:textInput("q") -- LÖVE sends the text after the press that ended the capture
        Input:keyReleased("q")
        Input:textInput("q")
        t.eq(quits, 0)
        Input:textInput(":")
        Input:textInput("q")
        t.eq(quits, 1, "works again afterwards")
    end)

    case("axis capture needs a fresh deflection past 0.5", function()
        context = CONTEXT.UI
        Input:gamepadAxis("lefty", 0.6)
        expectDispatched("navigate_down:pressed")

        local results = capture("gamepad")
        Input:gamepadAxis("lefty", 0.45)
        Input:gamepadAxis("lefty", 0.9)
        t.eq(results.count, 0, "already deflected")
        Input:gamepadAxis("lefty", 0)
        expectDispatched("navigate_down:released")
        Input:gamepadAxis("lefty", 0.45)
        t.eq(results.count, 0, "below capture threshold")
        Input:gamepadAxis("lefty", 0.8)
        t.eq(results.binding, "axis:lefty+")
        Input:gamepadAxis("lefty", 1)
        Input:gamepadAxis("lefty", 0)
        expectDispatched("", "captured deflection never navigates")

        local negative = capture("gamepad")
        Input:gamepadAxis("leftx", -0.7)
        t.eq(negative.binding, "axis:leftx-")
    end)

    case("axis presses at 0.4 and releases below 0.3", function()
        local function isAttackDown()
            return Input.isActionDown(ACTION.SECONDARY_ATTACK, CONTEXT.GAMEPLAY)
        end
        Input:gamepadAxis("triggerright", 0.39)
        t.eq(isAttackDown(), false)
        Input:gamepadAxis("triggerright", 0.4)
        t.eq(isAttackDown(), true)
        Input:gamepadAxis("triggerright", 0.35)
        Input:gamepadAxis("triggerright", 0.3)
        t.eq(isAttackDown(), true, "held between thresholds")
        Input:gamepadAxis("triggerright", 0.29)
        t.eq(isAttackDown(), false)
        Input:gamepadAxis("triggerright", 0.35)
        t.eq(isAttackDown(), false, "does not re-press below 0.4")
        expectDispatched("secondary_attack:pressed,secondary_attack:released")

        Input:gamepadAxis("leftx", -1)
        Input:gamepadAxis("leftx", 1)
        expectDispatched("move_left:pressed,move_left:released,move_right:pressed", "flick across center")
    end)

    case("aim stick has a deadzone and returns a unit vector", function()
        Input:gamepadAxis("rightx", 0.2)
        local x, y, isActive = Input.getAimStick()
        t.eq(x, 0)
        t.eq(y, 0)
        t.eq(isActive, false)

        Input:gamepadAxis("rightx", 0.3)
        Input:gamepadAxis("righty", -0.4)
        x, y, isActive = Input.getAimStick()
        t.near(x, 0.6)
        t.near(y, -0.8)
        t.eq(isActive, true)
    end)

    case("activeDevice follows the latest input", function()
        local function expectSwitch(from, to, label, send)
            Input.activeDevice = from
            send()
            t.eq(Input.activeDevice, to, label)
        end
        expectSwitch("gamepad", "kbm", "key", function()
            Input:keyPressed("j")
        end)
        expectSwitch("gamepad", "kbm", "mouse button", function()
            Input:mousePressed(1)
        end)
        expectSwitch("gamepad", "gamepad", "mouse jitter", function()
            Input:mouseMoved(2, 0)
        end)
        expectSwitch("gamepad", "kbm", "mouse move", function()
            Input:mouseMoved(2, -1)
        end)
        expectSwitch("kbm", "gamepad", "button", function()
            Input:gamepadPressed("a")
        end)
        expectSwitch("kbm", "kbm", "axis drift", function()
            Input:gamepadAxis("rightx", 0.3)
        end)
        expectSwitch("kbm", "gamepad", "axis", function()
            Input:gamepadAxis("rightx", -0.6)
        end)
    end)

    case("gamepadRemoved releases only gamepad input", function()
        Input:keyPressed("w")
        Input:gamepadPressed("x")
        Input:gamepadAxis("leftx", 1)
        Input:gamepadAxis("rightx", 1)
        dispatched = {}

        Input:gamepadRemoved()
        expectDispatched("move_right:released,primary_attack:released")
        expectDirection(0, -1, true, "keyboard still held")
        t.eq(Input.isActionDown(ACTION.PRIMARY_ATTACK), false)
        local _, _, isActive = Input.getAimStick()
        t.eq(isActive, false)

        Input:gamepadAxis("leftx", 1)
        expectDispatched("move_right:pressed", "reconnected")
    end)

    case("prompt labels cover configurable, fixed, fallback, navigate, unknown, and rebinds", function()
        local labels = {
            { "jump", "Space", "A" }, -- configurable
            { "confirm", "Enter", "A" }, -- fixed
            { "toggle_editor", "Tab", "Tab" }, -- keyboard-only fallback on gamepad
            { "navigate", "Arrows", "D-pad" }, -- prompt-only token
            { "unknown", "unknown", "unknown" }, -- unknown action fallback
        }
        for _, row in ipairs(labels) do
            t.eq(Input.getPromptLabel(row[1], "kbm"), row[2], row[1])
            t.eq(Input.getPromptLabel(row[1], "gamepad"), row[3], row[1])
        end
        Input.rebind("kbm", ACTION.JUMP, "mouse:4")
        t.eq(Input.getPromptLabel(ACTION.JUMP), "Mouse 4")
        Input.rebind("gamepad", ACTION.JUMP, "axis:righty+")
        t.eq(Input.getPromptLabel(ACTION.JUMP, "gamepad"), "R-Stick Down")
    end)

    case("resolvePrompts follows the active device and rebinds", function()
        local text = "Press {{input:jump}} / {{input:navigate}}"
        t.eq(Input.resolvePrompts(text), "Press Space / Arrows")
        Input:gamepadPressed("b")
        t.eq(Input.resolvePrompts(text), "Press A / D-pad")
        t.eq(Input.resolvePrompts(text, "kbm"), "Press Space / Arrows", "explicit device")

        Input.rebind("kbm", ACTION.JUMP, "key:j")
        Input:keyPressed("j")
        t.eq(Input.resolvePrompts(text), "Press J / Arrows")
        t.eq(Input.resolvePrompts("{{input:bogus}} {{other}}"), "{{input:bogus}} {{other}}")
        t.eq(select("#", Input.resolvePrompts(text)), 1, "returns only the text")
    end)

    case("every {{input:...}} token in src/ resolves cleanly on both devices", function()
        local tokens = {}
        local function scan(dir)
            for _, item in ipairs(love.filesystem.getDirectoryItems(dir)) do
                local path = dir .. "/" .. item
                local info = love.filesystem.getInfo(path)
                if info and info.type == "directory" then
                    scan(path)
                elseif item:match("%.lua$") then
                    local source = assert(love.filesystem.read(path))
                    for line in source:gmatch("[^\r\n]+") do
                        if not line:match("^%s*%-%-") then
                            for token in line:gmatch("{{input:([^}]+)}}") do
                                if token ~= "([%w_]+)" then
                                    tokens[token] = path
                                end
                            end
                        end
                    end
                end
            end
        end
        scan("src")
        t.ok(next(tokens) ~= nil, "found input tokens in src/")

        for token, sourcePath in pairs(tokens) do
            local raw = "{{input:" .. token .. "}}"
            for _, device in ipairs({ "kbm", "gamepad" }) do
                local resolved = Input.resolvePrompts(raw, device)
                t.ok(
                    not resolved:find("{{", 1, true),
                    ("%s (%s) left unresolved token on %s: %s"):format(token, sourcePath, device, resolved)
                )
            end
        end
    end)

    t.test("gamepad aim follows the stick at any height and falls back to facing", function()
        t.stub(Input, "activeDevice", "gamepad")
        t.stub(_G, "GStateStack", StateStack.new())
        Input.setHardwareInputEnabled(false)
        t.defer(function()
            Input.setHardwareInputEnabled(true)
        end)
        local stickX, stickY, isActive = 1, 0, true
        t.stub(Input, "getAimStick", function()
            return stickX, stickY, isActive
        end)
        local play = PlayState.new()
        t.defer(function()
            play:exitState()
        end)
        GStateStack:push(play)
        play.realm:loadMap("test-plateau", 128, 120, 4)
        play.realm:update(1 / 60)

        local player = play.realm.player
        t.eq(player.elevation, 32, "on raised ground")
        local dirX, dirY = player:getAimVector()
        t.near(dirX, 1)
        t.near(dirY, 0, nil, "stick right aims level from raised ground")

        stickX, stickY = 0, -1
        local aim = player:getRangedAim()
        t.near(aim.dirX, 0)
        t.near(aim.dirY, -1)

        isActive = false
        player.direction = "left"
        dirX, dirY = player:getAimVector()
        t.near(dirX, -1)
        t.near(dirY, 0)
    end)
end
