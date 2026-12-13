---Hanok fittings are instantiated at runtime. They are never
---written into the outdoor map, even if it is saved while the hanok is there.
local factory = require("src.vessel.husk.huskFactory")
local hanok = { ROTOR_PERIOD = 0.82 }

-- The first five shells have three poses. The buildings have five poses
-- each for unlit, lantern glow and the bright crest of the pulse.
function hanok.shellFrames(skin)
    return skin <= 5 and "1-3" or "1-15"
end

function hanok.shellFrame(skin, door, powered, time)
    if skin <= 5 then
        return 1 + math.floor(door * 2 + 0.5)
    end
    local glow = (powered or door > 0) and (1 + math.floor(time * 2) % 2) or 0
    return 1 + math.floor(door * 4 + 0.5) + 5 * glow
end

-- The exterior and all desks share the same ground anchor and frame clock.
local function fitting(key, size, frames, row, w, h, shadow, offset, options)
    local spec = options or {}
    spec.spriteKey, spec.width, spec.height = "hanok-" .. key, size, size
    spec.animOpts = { frames = frames, row = row, interval = 1 }
    spec.colliderWidth, spec.colliderHeight = w, h
    spec.shadow = { spriteKey = "shadow-wide-" .. shadow, offsetY = offset }
    return factory.define(spec)
end

function hanok.exterior(skin)
    return fitting("disguises", 48, hanok.shellFrames(skin), skin, 28, 10, "large", -2, {
        colliderOffsetY = -7,
        extraColliders = {
            { offsetX = -12, offsetY = -4, width = 6, height = 8 },
            { offsetX = 12, offsetY = -4, width = 6, height = 8 },
        },
    })
end

function hanok.model(skin)
    return fitting("models", 32, "1-1", skin, 18, 8, "medium", -2)
end

local function console(row)
    if row <= 2 then
        return fitting("console", 64, "1-10", row, 54, 28, "xlarge", -3, { shape = "octagon" })
    end
    return fitting("relay", 40, "1-10", row - 2, 34, 19, "large", -3, { shape = row == 4 and "octagon" or "rectangle" })
end

local scanner = factory.define({
    spriteKey = "hanok-scanner",
    width = 44,
    height = 20,
    baseY = 20,
    animOpts = { frames = "1-4", row = 1, interval = 1 },
    colliderWidth = 44,
    colliderHeight = 2,
    sensor = true,
})

-- The second row is the eight-frame vortex shared by every feed.
hanok.scannerFrames = Anim8.newGrid(44, 20, 352, 40)("1-4", 1, "1-8", 2)

---Live instruments and scanner previews use the same animated fittings.
function hanok.install(ctx, area, husks, points)
    local stations = {}
    for i, point in ipairs(area.stations) do
        local pattern = point.kind == "scanner" and scanner or console(point.row)
        local husk = pattern.spawn(ctx, point)
        local station = { kind = point.kind, husk = husk, primary = point.primary }
        if pattern == scanner then
            husk.animations.current = Anim8.newAnimation(hanok.scannerFrames, 1)
        elseif points then
            -- The live desk doubles as its own interaction target.
            station.label, station.x, station.y = "Flight controls", husk.x, husk.y
            station.rx = husk.colliderWidth / 2 + 14
            station.ry = point.ry or husk.colliderHeight / 2 + 22
            table.insert(points, station)
        end
        husk.animations.current:pause()
        table.insert(husks, husk)
        stations[i] = station
    end
    return stations
end

function hanok.scannerFrame(flight, time)
    return flight:inTransit() and (5 + math.floor(time * 12) % 8) or flight.berth
end

---Each main console row ends with seven grip poses in the same 64px frame
---as the rotor. The silver console on row two has no moving grip.
local designs = {}
function hanok.consoleArt(design)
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

-- Each row starts at the fixed socket, followed by the seven grip centres.
local altar = { { 44, 42 }, { 44, 33 }, { 45, 34 }, { 46, 36 }, { 48, 38 }, { 49, 41 }, { 50, 43 }, { 50, 44 } }
local mounts = {
    { { 55, 38 }, { 57, 30 }, { 58, 31 }, { 59, 33 }, { 60, 36 }, { 60, 39 }, { 59, 41 }, { 58, 42 } },
    altar,
    altar,
    altar,
    { { 44, 39 }, { 48, 27 }, { 49, 28 }, { 50, 31 }, { 50, 35 }, { 50, 39 }, { 50, 42 }, { 49, 43 } },
}

function hanok.brakePosition(station)
    local husk, mount = station.husk, mounts[station.design]
    local x, y = husk:getDrawPosition()
    x, y = x - husk.originX + 0.5, y - husk.originY + 0.5
    local base, tip = mount[1], mount[station.pose + 1]
    return x + tip[1], y + tip[2], x + base[1], y + base[2]
end

---Allow a couple of pixels around the visible grip and stem.
function hanok.onBrake(station, x, y)
    return Collision.distanceSquaredToSegment(x, y, hanok.brakePosition(station)) <= 5 * 5
end

---One altar cycle spans two beats, with independent rings and scrolls.
function hanok.rotorFrame(design, time)
    local beat = math.floor(time * 8 / hanok.ROTOR_PERIOD)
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
        -- Ease from the exact position at the start of materialisation to
        -- the bottom of the stroke, even if the ship spent a while in orbit.
        local start = (time - flight.elapsed) * 8 / hanok.ROTOR_PERIOD % 16
        local remaining = 1 - flight:landingProgress()
        return 10 + math.floor(16 - (16 - start) * remaining * remaining) % 16
    end
    return hanok.rotorFrame(design, time)
end

-- Draw both layers in one station's sort slot. The lever can move through
-- its full stroke without restarting the rotor or hiding the pilot.
local function drawConsole(animation, sheet, ...)
    love.graphics.draw(sheet, animation:getFrameInfo(...))
    love.graphics.draw(sheet, animation.grip, ...)
end

function hanok.sync(stations, flight, time)
    for _, station in ipairs(stations) do
        local husk = station.husk
        local current = husk.animations.current
        local frame
        if station.kind == "scanner" then
            frame = hanok.scannerFrame(flight, time)
        else
            if station.primary then
                local art = hanok.consoleArt(flight.console)
                if station.design ~= flight.console then
                    -- Share quads with the selector, keeping each desk's own animation and body.
                    current = Anim8.newAnimation(art.frames, 1)
                    current:pause()
                    current.draw = drawConsole
                    husk.grid, husk.animOpts = art.grid, art.opts
                    husk.spriteSheet, husk.animations.current = GArt[art.sheet], current
                    station.design = flight.console
                end
                station.pose = 1 + math.floor(flight.lever * (#art.grips - 1) + 0.5)
                current.grip = art.grips[station.pose]
            end
            frame = consoleFrame(station.design or 1, flight, time)
        end
        current:gotoFrame(frame)
    end
end

return hanok
