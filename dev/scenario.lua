--- Dev-only scripted playtest runner, built so coding agents can verify their own changes (play the
--- game, take screenshots, read an event log); not a test suite for humans to maintain.
--- `love . --scenario <name>` runs `dev/scenarios/<name>.lua`
--- against the real game: input goes through `Input` and `StateStack:handleInput` (held state via
--- `Input.setVirtualDown`, the cursor via `Input.setVirtualMousePosition` /
--- `Lens.setVirtualMouseWorldPosition`), time advances in fixed
--- steps, and the random seed is fixed so runs repeat. Normal runs never load this module.
---
--- A scenario file returns `function(s)`, where `s` is this module, and runs as a coroutine: `s.wait`
--- and `s.waitUntil` hand control back to the game for a frame. Checks print `PASS`/`FAIL` lines;
--- the process exits with status 1 when any check fails or anything errors, 0 otherwise.
---
--- Every Herald event, routed state input, and Vessel state change is logged with its frame number to
--- `dev/out/<scenario>/log.txt`.
---@class scenario
local scenario = {}

---@class ScenarioEvent
---@field frame integer Frame the event was decreed on.
---@field name string Herald event name.
---@field args any[] Event arguments as passed to `Herald.decree`.

---@class ScenarioRun
---@field name string Scenario path under `dev/scenarios/` without extension.
---@field realm Realm Active game realm.
---@field outputDir string Output directory for screenshots and logs.
---@field checks integer Total checks recorded.
---@field failures integer Failed checks recorded.
---@field done boolean Whether the scenario coroutine has finished.
---@field frame integer Current fixed-step frame number.
---@field events ScenarioEvent[] Logged Herald events.
---@field logFile file* Open handle for `log.txt`.

local FIXED_DT = 1 / 60
local RANDOM_SEED = 1
-- small window at an integer zoom (432 / 144 = 3) so it stays out of the way but stays crisp
local SCENARIO_WINDOW_WIDTH = 648
local SCENARIO_WINDOW_HEIGHT = 432
local ARENA_MAP = "test-arena"
local OUTPUT_ROOT = "dev/out"

---@type ScenarioRun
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
---@param kind "event"|"state"|"input" Log entry category.
---@param text string
---@return nil
local function log(kind, text)
    if run.done then
        return
    end

    run.logFile:write(string.format("%5d %-5s %s\n", run.frame, kind, text))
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
        log("state", string.format("%s %s -> %s", labelOf(self), previous, state))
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
    print(debug.traceback("SCENARIO ERROR: " .. tostring(message), 2))
    if run then
        run.logFile:close()
        print("LOG " .. run.outputDir .. "/log.txt")
    end
    return function()
        return 1
    end
end

---Print the summary and quit with the scenario's exit status.
---@return nil
local function finish()
    run.done = true
    local passed = run.checks - run.failures
    run.logFile:close()
    print("LOG " .. run.outputDir .. "/log.txt")
    print(string.format("SCENARIO %s: %d/%d checks passed", run.name, passed, run.checks))
    love.event.quit(run.failures > 0 and 1 or 0)
end

---Return the game's realm for direct inspection.
---@return Realm
function scenario.realm()
    return run.realm
end

---Return the player.
---@return Player
function scenario.player()
    return run.realm.player
end

---Advance the game by a number of fixed frames.
---@param frames? integer Defaults to 1.
---@return nil
function scenario.wait(frames)
    for _ = 1, frames or 1 do
        coroutine.yield()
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

---Record a check.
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
    print("FAIL " .. message)
    return false
end

---Press a key (string) or mouse button (integer) and hold it until `release`.
---Routes through the same `Input` entry points as LÖVE's callbacks.
---@param binding string|integer LOVE key constant or mouse button.
---@return nil
function scenario.press(binding)
    Input.setVirtualDown(binding, true)
    if type(binding) == "number" then
        Input:mousePressed(binding)
    else
        Input:keyPressed(binding)
    end
end

---Release a key or mouse button held with `press`.
---@param binding string|integer
---@return nil
function scenario.release(binding)
    Input.setVirtualDown(binding, false)
    if type(binding) == "number" then
        Input:mouseReleased(binding)
    else
        Input:keyReleased(binding)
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
    Lens.setVirtualMouseWorldPosition(x, y)
end

---Point the cursor at a screen position (for screen-space UI like menus).
---@param x number Screen X in pixels.
---@param y number Screen Y in pixels.
---@return nil
function scenario.aimScreen(x, y)
    Lens.setVirtualMouseWorldPosition(nil)
    Input.setVirtualMousePosition(x, y)
end

---Point the cursor at a vessel's current position.
---@param vessel Vessel
---@return nil
function scenario.aimAt(vessel)
    scenario.aim(vessel.x, vessel.y)
end

---Teleport a vessel and stop it.
---@param vessel Vessel
---@param x number
---@param y number
---@return nil
function scenario.place(vessel, x, y)
    vessel:setPosition(x, y)
    vessel:syncPosition()
    vessel:setLinearVelocity(0, 0)
end

---Spawn a Soul from its `SoulRegistry` name into the realm.
---With `ai = false` the Soul stays inert: it never wanders or chases, but still takes hits,
---stuns, and deals contact damage while overlapping.
---@param name string `SoulRegistry` key (e.g. "pointCamoRed").
---@param opts {x: number, y: number, ai?: boolean}
---@return Soul
function scenario.spawn(name, opts)
    local obj = { name = name, x = opts.x, y = opts.y }
    local soul = SoulSpawner.spawn(run.realm.physics, run.realm.player, obj, run.realm)
    assert(soul, "Unknown soul scantling: " .. name)
    table.insert(run.realm.souls, soul)

    if opts.ai == false then
        soul.ai = nil
        soul:changeState(NpcIdleState.STATE_NAME)
    end

    return soul
end

---Spawn a Husk from its `HuskRegistry` name into the realm.
---@param name string `HuskRegistry` key (e.g. "pointPottedPlant").
---@param opts {x: number, y: number}
---@return Husk
function scenario.spawnHusk(name, opts)
    local obj = { name = name, x = opts.x, y = opts.y }
    local husk = HuskSpawner.spawn(run.realm.physics, obj)
    assert(husk, "Unknown husk scantling: " .. name)
    table.insert(run.realm.husks, husk)
    return husk
end

---Save a PNG of this frame to `dev/out/<scenario>/<name>.png` and print its path.
---The capture happens after this frame is drawn.
---@param name string File name without extension.
---@return nil
function scenario.screenshot(name)
    local path = run.outputDir .. "/" .. name .. ".png"
    love.graphics.captureScreenshot(function(imageData)
        local file = assert(io.open(path, "wb"))
        file:write(imageData:encode("png"):getString())
        file:close()
    end)
    print("SCREENSHOT " .. path)
end

---Set up the realm in the empty arena and take over `love.update` to run the scenario.
---Call from `love.load` after `GStateStack` exists.
---@param name string Scenario path under `dev/scenarios/` without extension (e.g. "combat",
---"scratch/knockback").
---@return nil
function scenario.start(name)
    love.errorhandler = quitOnError

    local script = require("dev.scenarios." .. name:gsub("/", "."))
    assert(type(script) == "function", "Scenario must return function(s): " .. name)

    love.math.setRandomSeed(RANDOM_SEED)
    math.randomseed(RANDOM_SEED)

    -- vsync off: frames advance in fixed steps, so run them as fast as possible
    love.window.setMode(SCENARIO_WINDOW_WIDTH, SCENARIO_WINDOW_HEIGHT, { vsync = 0 })
    Lens.setZoom(View.getScale())

    local outputDir = love.filesystem.getSource() .. "/" .. OUTPUT_ROOT .. "/" .. name
    os.execute("mkdir -p \"" .. outputDir .. "\"")
    run = {
        name = name,
        outputDir = outputDir,
        checks = 0,
        failures = 0,
        done = false,
        frame = 0,
        events = {},
        logFile = assert(io.open(outputDir .. "/log.txt", "w")),
    }
    installLogging()

    GStateStack:push(PlayState.new())
    local realm = GStateStack:peek().realm
    run.realm = realm
    realm:loadMap(ARENA_MAP)
    local map = realm.map
    local tileW = map.tileWidth or map.tilewidth
    local tileH = map.tileHeight or map.tileheight
    scenario.place(realm.player, map.width * tileW / 2, map.height * tileH / 2)
    Lens.snapTo(realm.player, map)
    -- pin both screen and world cursors so the real mouse never steers the player or hovers UI
    Input.setVirtualMousePosition(0, 0)
    Lens.setVirtualMouseWorldPosition(realm.player.x + 16, realm.player.y)

    local thread = coroutine.create(function()
        script(scenario)
    end)

    -- Each frame: the script acts first (like input events), then the game advances one fixed step.
    local gameUpdate = love.update
    love.update = function()
        run.frame = run.frame + 1
        if not run.done then
            local ok, err = coroutine.resume(thread)
            if not ok then
                error(debug.traceback(thread, err), 0)
            end
            if coroutine.status(thread) == "dead" then
                finish()
            end
        end

        gameUpdate(FIXED_DT)
    end
end

return scenario
