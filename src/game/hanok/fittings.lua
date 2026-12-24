---Hanok transient fittings: exterior disguise shell, console desks, scanner feeds,
---handbrake lever hit geometry, and synchronized flight animations.
local factory = require("src.vessel.husk.huskFactory")

---@class HanokFittings
local fittings = {}

fittings.ROTOR_PERIOD = 0.82

local exteriorCache = {}
local modelCache = {}
local consoleCache = {}
local designs = {}
local scannerFrames = nil

---Return the anim8 frame range string for disguise `skin`.
---The first five playful shells have three poses; the traditional buildings have five poses across three glow states.
---@param skin integer
---@return string
function fittings.shellFrames(skin)
    return skin <= 5 and "1-3" or "1-15"
end

---Compute the active animation frame index for the outdoor disguise shell.
---@param skin integer
---@param door number Door open fraction in [0, 1].
---@param powered boolean
---@param time number Hanok clock in seconds.
---@return integer
function fittings.shellFrame(skin, door, powered, time)
    if skin <= 5 then
        return 1 + math.floor(door * 2 + 0.5)
    end
    local glow = (powered or door > 0) and (1 + math.floor(time * 2) % 2) or 0
    return 1 + math.floor(door * 4 + 0.5) + 5 * glow
end

-- The exterior and all desks share the same ground anchor and frame clock.
local function defineFitting(key, size, frames, row, w, h, shadow, offset, options)
    local spec = options or {}
    spec.spriteKey = "hanok-" .. key
    spec.width = size
    spec.height = size
    spec.animOpts = { frames = frames, row = row, interval = 1 }
    spec.colliderWidth = w
    spec.colliderHeight = h
    spec.shadow = { spriteKey = "shadow-wide-" .. shadow, offsetY = offset }
    return factory.define(spec)
end

---Return the cached Husk scantling for outdoor disguise `skin`.
---@param skin integer
---@return HuskScantling
function fittings.exterior(skin)
    if not exteriorCache[skin] then
        exteriorCache[skin] = defineFitting("disguises", 48, fittings.shellFrames(skin), skin, 28, 10, "large", -2, {
            colliderOffsetY = -7,
            extraColliders = {
                { offsetX = -12, offsetY = -4, width = 6, height = 8 },
                { offsetX = 12, offsetY = -4, width = 6, height = 8 },
            },
        })
    end
    return exteriorCache[skin]
end

---Return the cached Husk scantling for the miniature display model of disguise `skin`.
---@param skin integer
---@return HuskScantling
function fittings.model(skin)
    if not modelCache[skin] then
        modelCache[skin] = defineFitting("models", 32, "1-1", skin, 18, 8, "medium", -2)
    end
    return modelCache[skin]
end

local function consoleScantling(row)
    if not consoleCache[row] then
        if row <= 2 then
            consoleCache[row] = defineFitting("console", 64, "1-10", row, 54, 28, "xlarge", -3, { shape = "octagon" })
        else
            consoleCache[row] = defineFitting(
                "relay",
                40,
                "1-10",
                row - 2,
                34,
                19,
                "large",
                -3,
                { shape = row == 4 and "octagon" or "rectangle" }
            )
        end
    end
    return consoleCache[row]
end

local scannerScantling = factory.define({
    spriteKey = "hanok-scanner",
    width = 44,
    height = 20,
    baseY = 20,
    animOpts = { frames = "1-4", row = 1, interval = 1 },
    colliderWidth = 44,
    colliderHeight = 2,
    sensor = true,
})

local function getScannerFrames()
    if not scannerFrames then
        -- The second row is the eight-frame vortex shared by every feed.
        local imgW, imgH = GArt["hanok-scanner"]:getDimensions()
        scannerFrames = Anim8.newGrid(44, 20, imgW, imgH)("1-4", 1, "1-8", 2)
    end
    return scannerFrames
end

---Return the scanner quad for frame `index`.
---@param index integer
---@return love.Quad
function fittings.getScannerQuad(index)
    return getScannerFrames()[index]
end

---Spawn live or inert instrument stations for `area` and append interaction points when provided.
---@param ctx HuskSpawnContext
---@param area table
---@param husks? Husk[] Optional array to append spawned station Husks to (e.g. inert previews).
---@param points? table[]
---@return table[] stations
function fittings.install(ctx, area, husks, points)
    local stations = {}
    for i, point in ipairs(area.stations) do
        local pattern = point.kind == "scanner" and scannerScantling or consoleScantling(point.row)
        local husk = pattern.spawn(ctx, point)
        local station = { kind = point.kind, husk = husk, primary = point.primary }
        if pattern == scannerScantling then
            husk.animations.current = Anim8.newAnimation(getScannerFrames(), 1)
        elseif points then
            -- The live desk doubles as its own interaction target.
            station.label = "Flight controls"
            station.x = husk.x
            station.y = husk.y
            station.rx = husk.colliderWidth / 2 + 14
            station.ry = point.ry or husk.colliderHeight / 2 + 22
            table.insert(points, station)
        end
        husk.animations.current:pause()
        if husks then
            table.insert(husks, husk)
        end
        stations[i] = station
    end
    return stations
end

---Return the active frame index for the bridge scanner display.
---@param flight Flight
---@param time number
---@return integer
function fittings.scannerFrame(flight, time)
    return flight:inTransit() and (5 + math.floor(time * 12) % 8) or flight.berth
end

---Return cached sheet/quad metadata for primary console `design`.
---Each main console row ends with seven grip poses in the same 64px frame as the rotor.
---@param design integer
---@return table
function fittings.consoleArt(design)
    if not designs[design] then
        local original = design == 1
        local sheet = original and "hanok-console" or "hanok-altars"
        local row = original and 1 or design - 1
        local grid = Anim8.newGrid(64, 64, GArt[sheet]:getDimensions())
        local frames = original and "1-10" or "1-25"
        designs[design] = {
            sheet = sheet,
            grid = grid,
            opts = { frames = frames, row = row, interval = 1 },
            frames = grid(frames, row),
            grips = grid(original and "11-17" or "26-32", row),
        }
    end
    return designs[design]
end

-- Each row starts at the fixed socket, followed by the seven grip centers.
local altarMount = { { 44, 42 }, { 44, 33 }, { 45, 34 }, { 46, 36 }, { 48, 38 }, { 49, 41 }, { 50, 43 }, { 50, 44 } }
local mounts = {
    { { 55, 38 }, { 57, 30 }, { 58, 31 }, { 59, 33 }, { 60, 36 }, { 60, 39 }, { 59, 41 }, { 58, 42 } },
    altarMount,
    altarMount,
    altarMount,
    { { 44, 39 }, { 48, 27 }, { 49, 28 }, { 50, 31 }, { 50, 35 }, { 50, 39 }, { 50, 42 }, { 49, 43 } },
}

---Return the world-space segment `(tipX, tipY, baseX, baseY)` of the primary console's handbrake lever.
---@param station table
---@return number tipX
---@return number tipY
---@return number baseX
---@return number baseY
function fittings.brakePosition(station)
    local husk = station.husk
    local mount = mounts[station.design]
    local drawX, drawY = husk:getDrawPosition()
    local originX = drawX - husk.originX + 0.5
    local originY = drawY - husk.originY + 0.5
    local base = mount[1]
    local tip = mount[station.pose + 1]
    return originX + tip[1], originY + tip[2], originX + base[1], originY + base[2]
end

---Return whether world point `(x, y)` clicks the visible handbrake grip or stem.
---@param station table
---@param x number
---@param y number
---@return boolean
function fittings.onBrake(station, x, y)
    return Collision.distanceSquaredToSegment(x, y, fittings.brakePosition(station)) <= 5 * 5
end

---Return the active rotor frame index for `design` at clock `time`.
---@param design integer
---@param time number
---@return integer
function fittings.rotorFrame(design, time)
    local beat = math.floor(time * 8 / fittings.ROTOR_PERIOD)
    return design > 1 and (10 + beat % 16) or (3 + beat % 8)
end

local function consoleFrame(design, flight, time)
    if flight.phase == "landed" then
        return 1
    elseif flight.phase == "powered" then
        return design > 1 and (2 + math.floor(time * 5) % 8) or 2
    elseif flight.phase == "landing" then
        if design == 1 then
            return 3 + math.floor(time * 8 / 1.4) % 8
        end
        -- Ease from the exact position at the start of materialization to
        -- the bottom of the stroke, even if the ship spent a while in orbit.
        local start = (time - flight.elapsed) * 8 / fittings.ROTOR_PERIOD % 16
        local remaining = 1 - flight:landingProgress()
        return 10 + math.floor(16 - (16 - start) * remaining * remaining) % 16
    end
    return fittings.rotorFrame(design, time)
end

---Synchronize console designs, lever overlay quads, and scanner frames with `flight` and `time`.
---@param stations table[]
---@param flight Flight
---@param time number
---@return nil
function fittings.sync(stations, flight, time)
    for _, station in ipairs(stations) do
        local husk = station.husk
        local current = husk.animations.current
        local frame
        if station.kind == "scanner" then
            frame = fittings.scannerFrame(flight, time)
        else
            if station.primary then
                local art = fittings.consoleArt(flight.console)
                if station.design ~= flight.console then
                    -- Share quads with the selector, keeping each desk's own animation and body.
                    current = Anim8.newAnimation(art.frames, 1)
                    current:pause()
                    husk.grid = art.grid
                    husk.animOpts = art.opts
                    husk.spriteSheet = GArt[art.sheet]
                    husk.animations.current = current
                    station.design = flight.console
                end
                station.pose = 1 + math.floor(flight.lever * (#art.grips - 1) + 0.5)
                husk.overlayQuad = art.grips[station.pose]
            end
            frame = consoleFrame(station.design or 1, flight, time)
        end
        current:gotoFrame(frame)
    end
end

return fittings
