--- Dev-only scripted playtest runner, built so coding agents can verify their own changes (play the
--- game, take screenshots, read an event log); not a test suite for humans to maintain.
--- `love . --scenario <name>` runs `dev/scenarios/<name>.lua` (or `-` to read from stdin)
--- against the real game: input goes through the same `Input` event methods as hardware (the cursor
--- via `Input.setVirtualMousePosition` / `Lens.setVirtualMouseWorldPosition`), hardware input is
--- isolated, time advances in fixed steps (`--hz`, default 60, at least 30 because `love.update`
--- clamps longer steps), and the random seed is fixed so runs repeat. Normal runs never load this module.
---
--- A scenario file returns `function(s)`, where `s` is this module, and runs as a coroutine: `s.wait`
--- and `s.waitUntil` hand control back to the game for a frame. Checks print `PASS`/`FAIL` lines;
--- the process exits with status 1 when any check fails or anything errors, 0 otherwise.
---
--- Each scripted input, state change, Herald event, screenshot and failure is logged
--- with its frame number to a fresh `dev/out/<scenario>/log.txt`.
local capture = require("dev.capture")

---@class scenario
local scenario = {}

---@class ScenarioEvent
---@field frame integer Frame the event was decreed on.
---@field name string Herald event name.
---@field args any[] Event arguments as passed to `Herald.decree`.

---@class ScenarioStartOpts
---@field hz? string|number Simulation rate in Hz (defaults to 60).
---@field sheet? boolean Build a labeled `sheet.png` contact sheet in capture order on completion.

---@class ScenarioRun
---@field name string Scenario path under `dev/scenarios/` without extension, or `"stdin"`.
---@field outputDir string Output directory for screenshots and logs.
---@field hz number Simulation ticks per second.
---@field dt number Fixed time step (`1 / hz`).
---@field shots ScenarioShot[]? Captures retained only for an opt-in contact sheet.
---@field cursorWorld {x: number, y: number}? Current virtual world cursor, or nil when screen-pinned.
---@field checks integer Total checks recorded.
---@field failures integer Failed checks recorded.
---@field done boolean Whether the scenario coroutine has finished.
---@field skipping boolean Whether `skip` is advancing the game without drawing it.
---@field frame integer Current fixed-step frame number.
---@field events ScenarioEvent[] Logged Herald events.
---@field held table<string|integer, boolean> Bindings held by `press` or `gamepadAxis`.
---@field logFile file*? Open handle for `log.txt`.

local DEFAULT_HZ = 60
local RANDOM_SEED = 1
-- small window at an integer zoom (432 / 144 = 3) so it stays out of the way but stays crisp
local SCENARIO_WINDOW_WIDTH = 648
local SCENARIO_WINDOW_HEIGHT = 432
local ARENA_MAP = "test-arena"
local OUTPUT_ROOT = "dev/out"
local STDIN_OUTPUT_NAME = "stdin"

---@type ScenarioRun?
local run

-- readable kind names for log labels, most specific class first
local VESSEL_KINDS = {
    { class = Player, kind = "player" },
    { class = Npc, kind = "npc" },
    { class = Projectile, kind = "projectile" },
    { class = Husk, kind = "husk" },
}

---@type table<Vessel, string>
local vesselLabels = setmetatable({}, { __mode = "k" })
local labelCounts = {}

---Return a stable log label for a vessel, like "npc#2".
---@param vessel Vessel
---@return string
local function labelOf(vessel)
    local label = vesselLabels[vessel]
    if label then
        return label
    end

    local class = getmetatable(vessel)
    local kind = "vessel"
    for _, entry in ipairs(VESSEL_KINDS) do
        if class == entry.class then
            kind = entry.kind
            break
        end
    end

    labelCounts[kind] = (labelCounts[kind] or 0) + 1
    label = kind .. "#" .. labelCounts[kind]
    vesselLabels[vessel] = label
    return label
end

---Format a scalar for the log, rounding non-integer numbers to 2 decimals.
---@param value any
---@return string
local function formatScalar(value)
    if type(value) == "number" and value ~= math.floor(value) then
        return string.format("%.2f", value)
    end
    return tostring(value)
end

---Summarize a log value: vessels by label, tables by their scalar and vessel fields.
---@param value any
---@return string
local function describe(value)
    if type(value) ~= "table" then
        return formatScalar(value)
    end
    if value.collider then
        return labelOf(value)
    end

    local parts = {}
    for key, field in pairs(value) do
        local fieldType = type(field)
        if fieldType ~= "table" and fieldType ~= "function" and fieldType ~= "userdata" then
            table.insert(parts, key .. "=" .. formatScalar(field))
        elseif fieldType == "table" and field.collider then
            table.insert(parts, key .. "=" .. labelOf(field))
        end
    end
    table.sort(parts)
    return "{" .. table.concat(parts, " ") .. "}"
end

---Append a line to the run log.
---@param kind "event"|"state"|"input"|"key"|"mouse"|"pad"|"aim"|"shot"|"sheet"|"fail"|"error"|"run" Log entry category.
---@param text string
---@return nil
local function log(kind, text)
    if not run or run.done or not run.logFile then
        return
    end

    run.logFile:write(string.format("%5d %-5s %s\n", run.frame, kind, text))
end

---Format the active frame, state, map, and player coordinates for failure diagnostics.
---@return string
local function formatContext()
    local topState = GStateStack and GStateStack:peek() or nil
    local stateName = topState and topState.stateName or "none"
    local realm = scenario.realm()
    local mapName = realm and realm.mapData and realm.mapData.name or "none"
    local player = realm and realm.player or nil
    local playerText = "none"
    if player then
        playerText =
            string.format("(%.1f,%.1f elev=%.0f z=%.1f)", player.x, player.y, player.elevation or 0, player.z or 0)
    end

    return string.format("frame=%d state=%s map=%s player=%s", run and run.frame or 0, stateName, mapName, playerText)
end

---Close the run log handle safely.
---@return nil
local function closeLog()
    if run and run.logFile then
        run.logFile:close()
        run.logFile = nil
    end
end

---Wrap Herald and Vessel so every event and state change is recorded for the run.
---@return nil
local function installLogging()
    local decree = Herald.decree
    Herald.decree = function(name, ...)
        local args = { ... }
        table.insert(run.events, { frame = run.frame, name = name, args = args })
        local described = {}
        for i = 1, select("#", ...) do
            described[i] = describe(args[i])
        end
        log("event", name .. " " .. table.concat(described, " "))
        return decree(name, ...)
    end

    local changeState = Vessel.changeState
    Vessel.changeState = function(self, state, opts)
        local previous = self.stateMachine.currentState.stateName or "none"
        local sites = {}
        for level = 2, 4 do
            local info = debug.getinfo(level, "Sl")
            if not info then
                break
            end
            if info.currentline and info.currentline > 0 and info.short_src and info.short_src ~= "[C]" then
                local src = info.short_src:gsub("^%./", "")
                table.insert(sites, src .. ":" .. info.currentline)
            end
        end
        local suffix = #sites > 0 and (" @ " .. table.concat(sites, " < ")) or ""
        log("state", string.format("%s %s -> %s%s", labelOf(self), previous, state, suffix))
        return changeState(self, state, opts)
    end

    local handleInput = StateStack.handleInput
    StateStack.handleInput = function(self, action, phase)
        local topState = self:peek()
        if topState then
            log("input", string.format("%s %s %s", topState.stateName, action, phase))
        end
        return handleInput(self, action, phase)
    end
end

---Print the traceback and quit with status 1 instead of showing LÖVE's blocking error screen.
---@param message any
---@return fun(): integer
local function quitOnError(message)
    local trace = debug.traceback("SCENARIO ERROR: " .. tostring(message), 2)
    print(trace)
    if run then
        log("error", trace)
        closeLog()
        print("LOG " .. run.outputDir .. "/log.txt")
    end
    return function()
        return 1
    end
end

---Print the summary and quit with the scenario's exit status.
---@return nil
local function finish()
    scenario.releaseAll()
    if run.shots and #run.shots > 0 then
        local path = run.outputDir .. "/sheet.png"
        capture.save(path, capture.sheet(run.shots))
        log("sheet", path)
        print("SHEET " .. path)
    end
    run.done = true
    local passed = run.checks - run.failures
    closeLog()
    print("LOG " .. run.outputDir .. "/log.txt")
    print(string.format("SCENARIO %s: %d/%d checks passed", run.name, passed, run.checks))
    love.event.quit(run.failures > 0 and 1 or 0)
end

---Return the active realm from `GStateStack`, or nil when no gameplay realm is on the stack.
---@return Realm?
function scenario.realm()
    for i = #GStateStack.states, 1, -1 do
        local state = GStateStack.states[i]
        if state.stateName == PlayState.STATE_NAME then
            return (state --[[@as PlayState]]).realm
        end
    end

    return nil
end

---Return the active player, asserting that a gameplay realm is on the stack.
---@return Player
function scenario.player()
    local realm = assert(scenario.realm(), "scenario.player requires an active Realm")
    return assert(realm.player, "scenario.player requires an active Player")
end

---Return the configured simulation rate in Hz.
---@return number
function scenario.hz()
    return run.hz
end

---Return the fixed simulation step duration in seconds (`1 / hz`).
---@return number
function scenario.dt()
    return run.dt
end

---Return the current fixed-step frame number.
---@return integer
function scenario.frame()
    return run.frame
end

---Replace the state stack with a fresh `StartState` (title screen), matching normal startup.
---@return nil
function scenario.resetToTitle()
    while GStateStack:peek() do
        GStateStack:pop()
    end
    Transition.alpha = 0
    Transition.isActive = false
    scenario.aimScreen(0, 0)
    GStateStack:push(StartState.new())
end

---Advance the game by a number of fixed frames.
---@param frames? integer Defaults to 1.
---@return nil
function scenario.wait(frames)
    for _ = 1, frames or 1 do
        coroutine.yield()
    end
end

---Advance like `wait`, but draw only the last frame. For long simulations where nobody looks at the
---frames in between. Use `wait` when the code under test does its work while drawing.
---@param frames? integer Does nothing when nil, zero or negative.
---@return nil
function scenario.skip(frames)
    if not frames or frames <= 0 then
        return
    end
    run.skipping = true
    scenario.wait(frames - 1)
    run.skipping = false
    scenario.wait(1)
end

---Advance the game by `seconds` using the active `--hz` simulation rate.
---@param seconds number
---@return nil
function scenario.waitSeconds(seconds)
    if seconds > 0 then
        scenario.wait(math.max(1, math.floor(seconds * run.hz + 0.5)))
    end
end

---Advance frame by frame until `predicate` holds, checked before each frame.
---@param predicate fun(): boolean
---@param maxFrames integer Frames to wait before giving up.
---@return boolean held True when the predicate held within `maxFrames`.
function scenario.waitUntil(predicate, maxFrames)
    for _ = 1, maxFrames do
        if predicate() then
            return true
        end
        coroutine.yield()
    end

    return predicate()
end

---Return logged Herald events, optionally only those with a given name.
---@param name? string Herald event name (e.g. `Events.REALM_HIT_LANDED`).
---@return ScenarioEvent[]
function scenario.events(name)
    if not name then
        return run.events
    end

    local matching = {}
    for _, event in ipairs(run.events) do
        if event.name == name then
            table.insert(matching, event)
        end
    end
    return matching
end

---Advance frame by frame until a Herald event with this name is decreed after this call.
---@param name string Herald event name.
---@param maxFrames integer Frames to wait before giving up.
---@return ScenarioEvent? event The first matching event, or nil when none arrived in time.
function scenario.waitForEvent(name, maxFrames)
    local seen = #run.events
    local found
    scenario.waitUntil(function()
        for i = seen + 1, #run.events do
            if run.events[i].name == name then
                found = run.events[i]
                return true
            end
        end
        return false
    end, maxFrames)
    return found
end

---Record a check. Failed checks log frame, active state, map, and player position/height.
---@param condition any Truthy passes.
---@param message string What is being checked; include measured values when useful.
---@return boolean passed
function scenario.expect(condition, message)
    run.checks = run.checks + 1
    if condition then
        print("PASS " .. message)
        return true
    end

    run.failures = run.failures + 1
    local ctx = formatContext()
    local line = string.format("%s [%s]", message, ctx)
    log("fail", line)
    print("FAIL " .. line)
    return false
end

---Send a press or release through the same `Input` entry points as LÖVE's callbacks.
---@param binding string|integer
---@param isDown boolean
---@return nil
local function sendBinding(binding, isDown)
    local axis, sign = tostring(binding):match("^axis:(%a+)([+-])$")
    if axis then
        scenario.gamepadAxis(axis, isDown and tonumber(sign .. "1") or 0)
        return
    end

    run.held[binding] = isDown or nil
    local suffix = isDown and " pressed" or " released"
    local button = tostring(binding):match("^button:(%w+)$")
    if button then
        log("pad", button .. suffix)
        Input[isDown and "gamepadPressed" or "gamepadReleased"](Input, button)
    elseif type(binding) == "number" then
        log("mouse", binding .. suffix)
        Input[isDown and "mousePressed" or "mouseReleased"](Input, binding)
    else
        log("key", binding .. suffix)
        Input[isDown and "keyPressed" or "keyReleased"](Input, binding)
    end
end

---Press an input and hold it until `release`.
---@param binding string|integer LOVE key constant, mouse button number, `"button:<name>"`, or
---`"axis:<name>+"` / `"axis:<name>-"` for a fully deflected gamepad axis.
---@return nil
function scenario.press(binding)
    sendBinding(binding, true)
end

---Release an input held with `press`.
---@param binding string|integer
---@return nil
function scenario.release(binding)
    sendBinding(binding, false)
end

---Move a gamepad axis and hold it there.
---@param axis string LOVE gamepad axis (e.g. "leftx", "triggerright").
---@param value number Position in [-1, 1]; 0 releases it.
---@return nil
function scenario.gamepadAxis(axis, value)
    log("pad", string.format("%s %.2f", axis, value))
    run.held["axis:" .. axis .. "+"] = value > 0 or nil
    run.held["axis:" .. axis .. "-"] = value < 0 or nil
    Input:gamepadAxis(axis, value)
end

---Disconnect the gamepad, dropping everything held on it.
---@return nil
function scenario.gamepadRemoved()
    log("pad", "removed")
    for binding in pairs(run.held) do
        if tostring(binding):match("^button:") or tostring(binding):match("^axis:") then
            run.held[binding] = nil
        end
    end
    Input:gamepadRemoved()
end

---Release every input still held. Runs automatically when the scenario ends.
---@return nil
function scenario.releaseAll()
    local held = {}
    for binding in pairs(run.held) do
        table.insert(held, binding)
    end
    table.sort(held, function(a, b)
        return tostring(a) < tostring(b)
    end)
    for _, binding in ipairs(held) do
        scenario.release(binding)
    end
end

---Press, hold for some frames, then release.
---@param binding string|integer
---@param frames? integer Frames held. Defaults to 1.
---@return nil
function scenario.tap(binding, frames)
    scenario.press(binding)
    scenario.wait(frames)
    scenario.release(binding)
end

---Point the cursor at a world position.
---@param x number
---@param y number
---@return nil
function scenario.aim(x, y)
    log("aim", string.format("world %.2f %.2f", x, y))
    run.cursorWorld = { x = x, y = y }
    Lens.setVirtualMouseWorldPosition(x, y)
end

---Point the cursor at a screen position (for screen-space UI like menus).
---@param x number Screen X in pixels.
---@param y number Screen Y in pixels.
---@return nil
function scenario.aimScreen(x, y)
    log("aim", string.format("screen %.2f %.2f", x, y))
    run.cursorWorld = nil
    Lens.setVirtualMouseWorldPosition(nil)
    Input.setVirtualMousePosition(x, y)
end

---Point the cursor at a vessel's current visual draw position.
---@param vessel Vessel
---@return nil
function scenario.aimAt(vessel)
    scenario.aim(vessel:getDrawPosition())
end

scenario.worldToPixel = capture.worldToPixel

---Render only the active `Realm` into an offscreen `dpiscale = 1` `ImageData` for pixel tests.
---Distinct from full-stack `s.screenshot`, which captures `love.draw()` including stacked UI.
---@return love.ImageData
function scenario.captureRealm()
    local realm = assert(scenario.realm(), "scenario.captureRealm requires an active Realm")
    return capture.render(function()
        realm:draw()
    end)
end

---Teleport a vessel and stop it. When `elevation` is supplied, snaps height/footing cleanly.
---@param vessel Vessel
---@param x number
---@param y number
---@param elevation? number Supporting surface elevation in pixels.
---@return nil
function scenario.place(vessel, x, y, elevation)
    vessel:setPosition(x, y)
    vessel:syncPosition()
    vessel:setLinearVelocity(0, 0)
    if elevation ~= nil then
        vessel.elevation = elevation
        vessel.z = 0
        vessel.vz = 0
        vessel.isAirborne = false
        Height.wake(vessel)
        local realm = scenario.realm()
        if realm and realm.mapQuery then
            Height.updateFooting(vessel, realm.mapQuery)
        end
    end
end

---Spawn a Soul from its `SoulRegistry` name into the realm.
---With `ai = false` the Soul stays inert: it never wanders or chases, but still takes hits,
---stuns, and deals contact damage while overlapping.
---@param name string `SoulRegistry` key (e.g. "pointCamoRed").
---@param opts {x: number, y: number, ai?: boolean}
---@return Npc
function scenario.spawn(name, opts)
    local realm = assert(scenario.realm(), "scenario.spawn requires an active Realm")
    local obj = { id = name, x = opts.x, y = opts.y }
    local soul = SoulSpawner.spawn(realm:getSoulSpawnContext(), obj) --[[@as Npc?]]
    assert(soul, "Unknown soul scantling: " .. name)
    table.insert(realm.souls, soul)

    if opts.ai == false then
        soul.ai = nil
        soul:changeState(NpcIdleState.STATE_NAME)
    end

    return soul
end

---Spawn a Husk from its `HuskRegistry` name into the realm.
---@param name string `HuskRegistry` key (e.g. "pointPottedPlant").
---@param opts {x: number, y: number, props?: table<string, any>, uid?: string, apex?: integer}
---@return Husk
function scenario.spawnHusk(name, opts)
    local realm = assert(scenario.realm(), "scenario.spawnHusk requires an active Realm")
    local obj = { id = name, x = opts.x, y = opts.y, props = opts.props, uid = opts.uid, apex = opts.apex }
    local husk = HuskSpawner.spawn({
        physics = realm.physics,
        behaviorCtx = realm:getHuskBehaviorContext(),
    }, obj)
    assert(husk, "Unknown husk scantling: " .. name)
    realm:addHusk(husk)
    return husk
end

---Synchronously capture the full current `love.draw()` result (including stacked UI) to
---`dev/out/<scenario>/<name>.png` without advancing simulation ticks.
---Supports optional nearest-neighbor `focus` crops, integer `scale`, and virtual `cursor` reticle.
---@param name string File name without extension.
---@param opts? ScenarioScreenshotOpts
---@return nil
function scenario.screenshot(name, opts)
    assert(name ~= "" and not name:find("[/\\%c]"), "Expected a screenshot file name")
    assert(not run.shots or name ~= "sheet", "The name 'sheet' is reserved when using --sheet")
    local path = run.outputDir .. "/" .. name .. ".png"
    local pixels = capture.render(love.draw, opts, run.cursorWorld)
    local w, h = pixels:getDimensions()
    local png = capture.save(path, pixels)
    if run.shots then
        table.insert(run.shots, { name = name, frame = run.frame, width = w, height = h, png = png })
    end
    log("shot", name .. " " .. path)
    print("SCREENSHOT " .. path)
end

---Load a scenario function from `dev/scenarios/<name>.lua` or stdin when `name == "-"`.
---@param name string
---@return fun(s: scenario) script
local function loadScenarioScript(name)
    local script
    if name == "-" then
        local source = assert(io.stdin:read("*a"))
        assert(source ~= "", "Empty scenario script on stdin")
        script = assert(loadstring(source, "=stdin"))()
    else
        script = require("dev.scenarios." .. name:gsub("/", "."))
    end
    assert(type(script) == "function", "Scenario must return function(s): " .. name)
    return script
end

---Set up the realm in the empty arena and take over `love.update` to run the scenario.
---Call from `love.load` after `GStateStack` exists.
---@param name? string Scenario path under `dev/scenarios/` without extension (e.g. "combat",
---"scratch/knockback"), or `"-"` to read a scenario script from stdin.
---@param opts? ScenarioStartOpts
---@return nil
function scenario.start(name, opts)
    ---@diagnostic disable-next-line: duplicate-set-field
    love.errorhandler = quitOnError

    opts = opts or {}
    assert(name and name ~= "", "Missing scenario name")
    assert(
        name:match("^[%w_-][%w_/-]*$") and not name:find("//") and not name:match("/$"),
        "Invalid scenario name: " .. name
    )
    local runName = name == "-" and STDIN_OUTPUT_NAME or name
    local outputDir = love.filesystem.getSource() .. "/" .. OUTPUT_ROOT .. "/" .. runName
    os.execute("mkdir -p '" .. outputDir:gsub("'", "'\\''") .. "'")

    -- Start a fresh index before parsing the probe. Even a syntax error must supersede older shots.
    local logFile = assert(io.open(outputDir .. "/log.txt", "w"))
    logFile:setvbuf("line")
    local hz = tonumber(opts.hz or DEFAULT_HZ) or 0
    run = {
        name = runName,
        outputDir = outputDir,
        hz = hz,
        dt = hz > 0 and 1 / hz or 0,
        shots = opts.sheet and {} or nil,
        checks = 0,
        failures = 0,
        done = false,
        skipping = false,
        frame = 0,
        events = {},
        held = {},
        logFile = logFile,
    }
    assert(run.dt > 0 and run.dt < math.huge, "Invalid --hz value: " .. tostring(opts.hz))
    assert(run.dt <= MAX_DT, "--hz must be at least 30: love.update clamps longer steps to MAX_DT")
    log("run", string.format("%s %g Hz seed=%d", runName, hz, RANDOM_SEED))
    love.math.setRandomSeed(RANDOM_SEED)
    math.randomseed(RANDOM_SEED)

    -- HUMP and the debug FPS overlay read the timer independently of the step passed to love.update.
    ---@diagnostic disable-next-line: duplicate-set-field
    love.timer.getDelta = scenario.dt
    ---@diagnostic disable-next-line: duplicate-set-field
    love.timer.getFPS = scenario.hz
    -- `love.run` sleeps 1ms per frame to spare the CPU, and draws only while the window is active.
    ---@diagnostic disable-next-line: duplicate-set-field
    love.timer.sleep = function() end
    local isActive = love.graphics.isActive
    ---@diagnostic disable-next-line: duplicate-set-field
    love.graphics.isActive = function()
        return not run.skipping and isActive()
    end
    Input.setHardwareInputEnabled(false)
    for _, callback in ipairs({
        "keypressed",
        "keyreleased",
        "textinput",
        "mousepressed",
        "mousereleased",
        "mousemoved",
        "gamepadpressed",
        "gamepadreleased",
        "gamepadaxis",
        "joystickremoved",
    }) do
        love[callback] = function() end
    end

    local script = loadScenarioScript(name)
    love.window.setMode(SCENARIO_WINDOW_WIDTH, SCENARIO_WINDOW_HEIGHT, { vsync = 0 })
    Lens.setZoom(View.getScale())
    Fonts.rebuild(View.getScale())
    installLogging()

    GStateStack:push(PlayState.new())
    local realm = assert(scenario.realm(), "PlayState did not initialize a Realm")
    realm:loadMap(ARENA_MAP)
    local mapQuery = assert(realm.mapQuery, "Realm did not build a MapQuery")
    scenario.place(realm.player, mapQuery.width * mapQuery.tileWidth / 2, mapQuery.height * mapQuery.tileHeight / 2)
    Lens.snapTo(realm.player, mapQuery)
    -- pin both screen and world cursors so the real mouse never steers the player or hovers UI
    Input.setVirtualMousePosition(0, 0)
    scenario.aim(realm.player.x + 16, realm.player.y)

    local thread = coroutine.create(function()
        script(scenario)
    end)

    -- Each frame: the script acts first (like input events), then the game advances one fixed step.
    local gameUpdate = love.update
    ---@diagnostic disable-next-line: duplicate-set-field
    love.update = function()
        if run.done then
            return
        end

        run.frame = run.frame + 1
        local ok, err = coroutine.resume(thread)
        if not ok then
            error(debug.traceback(thread, err), 0)
        end
        if coroutine.status(thread) == "dead" then
            finish()
            return
        end

        gameUpdate(run.dt)
    end
end

return scenario
